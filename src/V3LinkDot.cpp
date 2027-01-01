// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Resolve module/signal name references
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
// LinkDot TRANSFORMATIONS:
//      Top-down traversal in LinkDotFindVisitor
//          Cells:
//              Make graph of cell hierarchy
//          Var/Funcs's:
//              Collect all names into symtable under appropriate cell
//      Top-down traversal in LinkDotScopeVisitor
//          Find VarScope versions of signals (well past original link)
//      Top-down traversal in LinkDotParamVisitor
//          Create implicit signals
//      Top-down traversal in LinkDotResolveVisitor
//          VarXRef/Func's:
//              Find appropriate named cell and link to var they reference
//*************************************************************************
// Interfaces:
//      CELL (.port (ifref)
//                     ^--- cell                 -> IfaceDTypeRef(iface)
//                     ^--- cell.modport         -> IfaceDTypeRef(iface,modport)
//                     ^--- varref(input_ifref)  -> IfaceDTypeRef(iface)
//                     ^--- varref(input_ifref).modport -> IfaceDTypeRef(iface,modport)
//      FindVisitor:
//          #1: Insert interface Vars
//          #2: Insert ModPort names
//        IfaceVisitor:
//          #3: Update ModPortVarRef to point at interface vars (after #1)
//          #4: Create ModPortVarRef symbol table entries
//        FindVisitor-insertIfaceRefs()
//          #5: Resolve IfaceRefDtype modport names (after #2)
//          #7: Record sym of IfaceRefDType and aliased interface and/or modport (after #4,#5)
//      insertAllScopeAliases():
//          #8: Insert modport's symbols under IfaceRefDType (after #7)
//      ResolveVisitor:
//          #9: Resolve general variables, which may point into the interface or modport (after #8)
//      LinkResolve:
//          #10: Unlink modports, not needed later except for JSON/Lint
//*************************************************************************
// TOP
//      {name-of-top-modulename}
//      a          (VSymEnt->AstCell)
//        {name-of-cell}
//        {name-of-cell-module}
//        aa         (VSymEnt->AstCell)
//          var        (AstVar) -- no sub symbol table needed
//          beg        (VSymEnt->AstBegin) -- can see "upper" a's symbol table
//          beg        (VSymEnt->AstCellInline) -- once V3Begin flattened it, prefix "beg__DOT__"
//      b          (VSymEnt->AstCell)
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3LinkDot.h"

#include "V3Assert.h"
#include "V3Class.h"
#include "V3Const.h"
#include "V3ConstPool.h"
#include "V3Global.h"
#include "V3Graph.h"
#include "V3LinkDotIfaceCapture.h"
#include "V3MemberMap.h"
#include "V3Parse.h"
#include "V3Randomize.h"
#include "V3Stats.h"
#include "V3String.h"
#include "V3SymTable.h"
#include "V3UniqueNames.h"
#include "V3Width.h"

#include <algorithm>
#include <cstdlib>
#include <iterator>
#include <limits>
#include <map>
#include <unordered_map>
#include <unordered_set>
#include <vector>

VL_DEFINE_DEBUG_FUNCTIONS;

static string extractDottedPath(AstNode* nodep, bool& hasPartSelect) {
    if (AstParseRef* const refp = VN_CAST(nodep, ParseRef)) {
        return refp->name();
    } else if (AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
        return refp->name();
    } else if (AstClassOrPackageRef* const refp = VN_CAST(nodep, ClassOrPackageRef)) {
        return refp->name();
    } else if (AstDot* const dotp = VN_CAST(nodep, Dot)) {
        const string lhs = extractDottedPath(dotp->lhsp(), hasPartSelect);
        const string rhs = extractDottedPath(dotp->rhsp(), hasPartSelect);
        return VString::dot(lhs, dotp->colon() ? "::" : ".", rhs);
    } else if (VN_IS(nodep, SelBit) || VN_IS(nodep, SelExtract) || VN_IS(nodep, SelPlus)
               || VN_IS(nodep, SelMinus)) {
        hasPartSelect = true;
        return "";
    }
    return "";
}
static string assertCtlIndexSuffix(AstConst* const constp) {
    const V3Number& num = constp->num();
    if (num.isOpaque() || num.isFourState()) return "";
    // Complement negative values to check the non-sign bits before narrowing.
    V3Number significant{constp, num.width()};
    if (constp->isSigned() && num.isNegative()) {
        significant.opNot(num);
    } else {
        significant.opAssign(num);
    }
    if (significant.widthToFit() > VL_IDATASIZE - 1) return "";
    V3Number index{constp, VL_IDATASIZE};
    if (constp->isSigned()) {
        index.opExtendS(num, num.width());
    } else {
        index.opAssign(num);
    }
    return "__BRA__" + AstNode::encodeNumber(static_cast<int32_t>(index.toUInt())) + "__KET__";
}

// Use only already-folded indices for the cache probe, without resolving or diagnosing them.
static string constantAssertCtlPath(AstNode* nodep) {
    if (const AstParseRef* const refp = VN_CAST(nodep, ParseRef)) return refp->name();
    if (const AstDot* const dotp = VN_CAST(nodep, Dot)) {
        const string lhs = constantAssertCtlPath(dotp->lhsp());
        const string rhs = constantAssertCtlPath(dotp->rhsp());
        return lhs.empty() || rhs.empty() ? "" : VString::dot(lhs, ".", rhs);
    }
    if (const AstSelBit* const selp = VN_CAST(nodep, SelBit)) {
        AstConst* const constp = VN_CAST(selp->bitp(), Const);
        if (!constp) return "";
        const string suffix = assertCtlIndexSuffix(constp);
        const string base = constantAssertCtlPath(selp->fromp());
        return base.empty() || suffix.empty() ? "" : base + suffix;
    }
    return "";
}

// Record declaration owners after parameter elaboration, but materialize state
// only when a control statement selects a site.
class LinkDotAssertCtlSites final : public VNVisitor {
    struct Site final {
        AstNodeModule* ownerp;
        VAssertType type;
        VAssertDirectiveType directive;
    };
    AstNetlist* const m_rootp;
    AstNodeModule* m_modp = nullptr;
    AstCDType* m_dtypep = nullptr;
    int m_number = 0;
    std::unordered_map<const AstNodeStmt*, Site> m_sites;
    std::vector<std::pair<AstNodeModule*, AstVar*>> m_declarations;
    // Proven top selectors in encounter order, not expanded yet.
    std::vector<std::pair<AstModule*, AstAssertCtlArgs*>> m_wholeModel;
    // Repeated references to the same top within one selector select it only once.
    std::unordered_map<const AstAssertCtlArgs*, const AstModule*> m_wholeModelTop;
    // Shared targets of all sites below each top module (see wholeModelSet)
    std::unordered_map<const AstNodeModule*, AstAssertCtlTargetSet*> m_wholeModelSets;
    // Identical absolute subtrees at the same depth limit share one early target list.
    std::unordered_map<string, std::unordered_map<uint32_t, AstAssertCtlTargetSet*>>
        m_absoluteScopes;
    std::vector<AstAssertCtlTargetSet*> m_pendingSets;
    // Interned structural occurrences, independent of lexical blocks and flattened names.
    std::unordered_map<const VSymEnt*, AstAssertCtlCaller*> m_callers;

    void addSite(AstNodeStmt* nodep, VAssertType type, VAssertDirectiveType directive) {
        if (type == VAssertType::INTERNAL) return;
        m_sites.emplace(nodep, Site{m_modp, type, directive});
    }
    void visit(AstNodeModule* nodep) override {
        VL_RESTORER(m_modp);
        m_modp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstAssert* nodep) override {
        addSite(nodep, nodep->userType(), nodep->directive());
        iterateChildren(nodep);
    }
    void visit(AstCover* nodep) override {
        addSite(nodep, nodep->userType(), nodep->directive());
        iterateChildren(nodep);
    }
    void visit(AstIf* nodep) override {
        const VAssertType type = nodep->uniquePragma()    ? VAssertType::UNIQUE
                                 : nodep->unique0Pragma() ? VAssertType::UNIQUE0
                                                          : VAssertType::INTERNAL;
        addSite(nodep, type, VAssertDirectiveType::ASSERT);
        iterateChildren(nodep);
    }
    void visit(AstCase* nodep) override {
        const VAssertType type = nodep->priorityPragma()  ? VAssertType::PRIORITY
                                 : nodep->uniquePragma()  ? VAssertType::UNIQUE
                                 : nodep->unique0Pragma() ? VAssertType::UNIQUE0
                                                          : VAssertType::INTERNAL;
        addSite(nodep, type, VAssertDirectiveType::ASSERT);
        iterateChildren(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    explicit LinkDotAssertCtlSites(AstNetlist* rootp)
        : m_rootp{rootp} {
        iterate(rootp);
    }
    AstAssertCtlCaller* callerp(const VSymEnt* symp) {
        if (!symp) return nullptr;
        AstNode* const nodep = symp->nodep();
        AstCell* const cellp = VN_CAST(nodep, Cell);
        if (!cellp && !VN_IS(nodep, Module)) return callerp(symp->parentp());
        const auto found = m_callers.find(symp);
        if (found != m_callers.end()) return found->second;
        AstVar* const originp = cellp ? cellp->assertCtlIfaceOriginp() : nullptr;
        // The placeholder above a top interface is not a physical parent occurrence.
        AstAssertCtlCaller* const parentp = originp ? nullptr : callerp(symp->parentp());
        AstNode* const anchorp = originp ? static_cast<AstNode*>(originp) : nodep;
        AstAssertCtlCaller* const resultp
            = new AstAssertCtlCaller{nodep->fileline(), parentp, anchorp};
        m_rootp->addMiscsp(resultp);
        m_callers.emplace(symp, resultp);
        return resultp;
    }
    bool deferWholeModel(AstModule* topp, AstAssertCtlArgs* argsp) {
        const auto entry = m_wholeModelTop.emplace(argsp, topp);
        if (entry.second) m_wholeModel.emplace_back(topp, argsp);
        return entry.first->second == topp;
    }
    // Share concrete subtree enumeration without changing the operation's operands.
    void shareAbsoluteScope(AstNode* scopep, AstAssertCtlArgs* argsp, const string& instancePath,
                            const string& childPath);
    bool reuseCompoundScope(const string& key, AstAssertCtlArgs* argsp);
    void rememberCompoundScope(const string& key, AstAssertCtlArgs* argsp);
    // Delay enumeration of proven whole-model scopes and insertion of state declarations.
    void attach();
    // Targets of all sites below a top module, shared by every selector of the whole model
    AstAssertCtlTargetSet* wholeModelSet(AstNodeModule* topp, FileLine* flp);
    AstVar* select(AstNodeStmt* nodep, AstNodeModule*& ownerpr) {
        const auto it = m_sites.find(nodep);
        if (it == m_sites.end()) return nullptr;
        const Site& site = it->second;
        ownerpr = site.ownerp;
        if (AstVar* const varp = nodep->controlVarp()) return varp;
        FileLine* const flp = nodep->fileline();
        if (!m_dtypep) {
            m_dtypep = new AstCDType{flp, "VlAssertControl"};
            m_rootp->typeTablep()->addTypesp(m_dtypep);
        }
        AstVar* const varp = new AstVar{flp, VVarType::MODULETEMP,
                                        "__VassertControl" + std::to_string(m_number++), m_dtypep};
        varp->lifetime(VLifetime::STATIC_EXPLICIT);
        varp->isInternal(true);
        varp->setIgnoreSchedWrite();
        const int typeBit = V3Number::log2bQuad(static_cast<uint32_t>(site.type));
        varp->assertCtlMask(static_cast<uint32_t>(site.directive)
                            << (VAssertDirectiveType::MASK_WIDTH * typeBit));
        m_declarations.emplace_back(site.ownerp, varp);
        nodep->controlVarp(varp);
        return varp;
    }
};

static void warnAssertControlHierarchy(AstNode* locationp, const AstCell* cellp,
                                       const string& path) {
    locationp->v3warn(E_UNSUPPORTED, "Unsupported: Assertion control across hierarchical instance "
                                         << cellp->prettyNameQ() << ": '"
                                         << AstNode::prettyName(path) << "'.");
}

// Zero or a dynamic level can reach any child. A signed negative level reaches none.
static uint32_t assertCtlTraversalLimit(const AstAssertCtlArgs* argsp) {
    constexpr uint32_t unlimited = std::numeric_limits<uint32_t>::max();
    const AstConst* const levelp = VN_CAST(argsp->levelp(), Const);
    if (!levelp || levelp->num().isOpaque() || levelp->num().isFourState()) return unlimited;
    if (levelp->isSigned() && levelp->num().isNegative()) return 0;
    if (levelp->num().isEqZero() || !levelp->num().fitsInUInt()) return unlimited;
    return levelp->toUInt();
}

// Assertion selection is done before V3Begin removes lexical scopes. The emitted
// references use normal VarXRef/VarScope identity, never runtime path matching.
class AssertControlTargetVisitor final : public VNVisitor {
    LinkDotAssertCtlSites& m_sites;  // Indexed assertion declarations
    AstAssertCtlArgs* const m_argsp;  // Selector receiving the resolved targets
    std::unordered_map<string, AstAssertCtlTarget*>& m_targets;  // Targets by concrete name
    string m_instancePath;  // Current module-instance path
    string m_childPath;  // Path including lexical/generate scopes for child traversal
    int m_depth = 0;  // Module-instance depth relative to the selected scope
    const bool m_optional;  // Sites of one of several elaborations reached by an upward name
    const bool m_absolute;  // Sites named by an absolute path, the same from every instance
    const bool m_moduleRelative;  // Paths normalized relative to the caller module
    const AstNodeModule* m_classp = nullptr;  // Class whose code references the state
    const uint32_t m_limit;  // Exclusive depth bound for child traversal
    void addTarget(AstNode* nodep, AstVar* varp, AstNodeModule* ownerp, bool forward) {
        const string key
            = (m_moduleRelative ? "\x01"s : ""s) + VString::dot(m_instancePath, ".", varp->name());
        const auto pair = m_targets.emplace(key, nullptr);
        if (!pair.second) {
            pair.first->second->depth(std::min(pair.first->second->depth(), m_depth));
            return;
        }
        // The control updates a state, but only reads the handle of a forwarded block
        const VAccess access = forward ? VAccess::READ : VAccess::READWRITE;
        AstNodeVarRef* const refp
            = m_instancePath.empty()
                  ? static_cast<AstNodeVarRef*>(new AstVarRef{m_argsp->fileline(), varp, access})
                  : static_cast<AstNodeVarRef*>(
                        new AstVarXRef{m_argsp->fileline(), varp, m_instancePath, access});
        if (AstVarRef* const varRefp = VN_CAST(refp, VarRef)) {
            if (VN_IS(ownerp, Package) || (VN_IS(ownerp, Class) && ownerp != m_classp)) {
                varRefp->classOrPackagep(ownerp);
            }
        }
        if (AstVarXRef* const xrefp = VN_CAST(refp, VarXRef)) {
            xrefp->assertCtlOptional(m_optional);
            xrefp->assertCtlAbsolute(m_absolute);
        }
        AstAssertCtlTarget* const targetp
            = new AstAssertCtlTarget{nodep->fileline(), refp, m_depth, m_moduleRelative, forward};
        pair.first->second = targetp;
        m_argsp->addTargetsp(targetp);
    }
    void visit(AstNodeModule*) override {}  // Not nested declarations or templates
    void visit(AstCell* nodep) override {
        if (static_cast<uint32_t>(m_depth + 1) >= m_limit) return;
        AstNodeModule* const modp = nodep->modp();
        if (v3Global.opt.hierarchical() && modp->hierBlock()) {
            // The plan Verilates this block to let controls above it select its assertions
            modp->hierAssertCtl(true);
            return;
        }
        VL_RESTORER_COPY(m_instancePath);
        VL_RESTORER_COPY(m_childPath);
        VL_RESTORER(m_depth);
        m_instancePath = VString::dot(m_childPath, ".", nodep->name());
        m_childPath = m_instancePath;
        ++m_depth;
        if (modp->verilatorLib() && v3Global.opt.hierBlocks().count(modp->origName())) {
            // A Verilated hierarchical block: its library adds all of its sites at this depth
            modp->hierAssertCtl(true);  // Model declares the library function (see V3EmitCSyms)
            addTarget(nodep, modp->libWrapperVarp("handle__V"), modp, true);
            return;
        }
        iterateAndNextNull(modp->stmtsp());
    }
    void visit(AstGenBlock* nodep) override {
        VL_RESTORER_COPY(m_childPath);
        m_childPath = VString::dot(m_childPath, ".", nodep->name());
        iterateChildren(nodep);
    }
    void visit(AstNode* nodep) override {
        if (AstNodeStmt* const stmtp = VN_CAST(nodep, NodeStmt)) {
            AstNodeModule* ownerp = nullptr;
            if (AstVar* const varp = m_sites.select(stmtp, ownerp)) {
                addTarget(nodep, varp, ownerp, false);
            }
        }
        iterateChildren(nodep);
    }

public:
    AssertControlTargetVisitor(LinkDotAssertCtlSites& sites, AstNode* nodep,
                               AstAssertCtlArgs* argsp, const string& instancePath,
                               const string& childPath,
                               std::unordered_map<string, AstAssertCtlTarget*>& targets,
                               bool optional = false, bool absolute = false,
                               const AstNodeModule* classp = nullptr, bool moduleRelative = false)
        : m_sites{sites}
        , m_argsp{argsp}
        , m_targets{targets}
        // An absolute path is resolved from $root, so no closer scope of the same name hides it
        , m_instancePath{absolute && !instancePath.empty() ? "$root." + instancePath
                                                           : instancePath}
        , m_childPath{absolute && !childPath.empty() ? "$root." + childPath : childPath}
        , m_optional{optional}
        , m_absolute{absolute}
        , m_moduleRelative{moduleRelative}
        , m_classp{classp}
        , m_limit{assertCtlTraversalLimit(argsp)} {
        if (AstCell* const cellp = VN_CAST(nodep, Cell)) {
            iterateAndNextNull(cellp->modp()->stmtsp());
        } else if (AstNodeModule* const modp = VN_CAST(nodep, NodeModule)) {
            iterateAndNextNull(modp->stmtsp());
        } else {
            iterateChildren(nodep);
        }
    }
};

void LinkDotAssertCtlSites::shareAbsoluteScope(AstNode* scopep, AstAssertCtlArgs* argsp,
                                               const string& instancePath,
                                               const string& childPath) {
    const auto entry
        = m_absoluteScopes[childPath].try_emplace(assertCtlTraversalLimit(argsp), nullptr);
    if (entry.second) {
        std::unordered_map<string, AstAssertCtlTarget*> targets;
        AssertControlTargetVisitor{*this,     scopep,  argsp, instancePath,
                                   childPath, targets, false, true};
        if (argsp->targetsp()) {
            AstAssertCtlTargetSet* const setp = new AstAssertCtlTargetSet{
                argsp->fileline(), argsp->targetsp()->unlinkFrBackWithNext()};
            entry.first->second = setp;
            m_pendingSets.push_back(setp);
        }
    }
    argsp->sharedp(entry.first->second);
}

bool LinkDotAssertCtlSites::reuseCompoundScope(const string& key, AstAssertCtlArgs* argsp) {
    const auto found = m_absoluteScopes.find(key);
    if (found == m_absoluteScopes.end()) return false;
    const auto atDepth = found->second.find(assertCtlTraversalLimit(argsp));
    if (atDepth == found->second.end()) return false;
    argsp->sharedp(atDepth->second);
    return true;
}

void LinkDotAssertCtlSites::rememberCompoundScope(const string& key, AstAssertCtlArgs* argsp) {
    // Deferred top selectors and caller-dependent routes use their own sharing.
    if (argsp->sharedp() || argsp->setsp() || m_wholeModelTop.count(argsp)) return;
    for (const AstAssertCtlTarget* const targetp : argsp->targetspList()) {
        const AstVarXRef* const refp = VN_CAST(targetp->statep(), VarXRef);
        if (!refp || !refp->assertCtlAbsolute() || refp->assertCtlOptional()) return;
    }
    if (!argsp->targetsp()) return;
    AstAssertCtlTargetSet* const setp
        = new AstAssertCtlTargetSet{argsp->fileline(), argsp->targetsp()->unlinkFrBackWithNext()};
    m_pendingSets.push_back(setp);
    m_absoluteScopes[key].emplace(assertCtlTraversalLimit(argsp), setp);
    argsp->sharedp(setp);
}

AstAssertCtlTargetSet* LinkDotAssertCtlSites::wholeModelSet(AstNodeModule* topp, FileLine* flp) {
    const auto entry = m_wholeModelSets.try_emplace(topp, nullptr);
    if (entry.second) {
        const string& top = topp->name();
        std::unordered_map<string, AstAssertCtlTarget*> targets;
        // The shared list is independent of any individual call's depth and type filters.
        AstAssertCtlArgs* const prototypep = new AstAssertCtlArgs{flp, nullptr, nullptr};
        AssertControlTargetVisitor{*this, topp, prototypep, top, top, targets, false, true};
        if (prototypep->targetsp()) {
            AstAssertCtlTargetSet* const setp
                = new AstAssertCtlTargetSet{flp, prototypep->targetsp()->unlinkFrBackWithNext()};
            m_rootp->addMiscsp(setp);
            entry.first->second = setp;
        }
        VL_DO_DANGLING(prototypep->deleteTree(), prototypep);
    }
    return entry.first->second;
}

void LinkDotAssertCtlSites::attach() {
    for (AstAssertCtlTargetSet* const setp : m_pendingSets) m_rootp->addMiscsp(setp);
    // Explicit top selectors are model-local even if Verilator also emits a main.
    for (const auto& selector : m_wholeModel) {
        selector.second->sharedp(wholeModelSet(selector.first, selector.second->fileline()));
    }
    // A control above this hierarchical block selects all of its sites, as from its top
    if (v3Global.opt.hierAssertCtl()) {
        AstNodeModule* const topp = m_rootp->topModulep();
        m_rootp->assertCtlExportp(wholeModelSet(topp, topp->fileline()));
    }
    for (const auto& declaration : m_declarations) {
        declaration.first->addStmtsp(declaration.second);
    }
    if (v3Global.opt.stats()) {
        V3Stats::addStatSum("LinkDot, Assertion control states", m_declarations.size());
    }
}

static string assertionScopePath(const VSymEnt* symp) {
    std::vector<string> names;
    for (; symp; symp = symp->parentp()) {
        const AstNode* const nodep = symp->nodep();
        const AstNodeModule* const modp = VN_CAST(nodep, NodeModule);
        if (VN_IS(nodep, Cell) || VN_IS(nodep, GenBlock) || VN_IS(nodep, NodeBlock)
            || VN_IS(nodep, NodeFTask) || (modp && modp->isTop())) {
            if (!nodep->name().empty()) names.push_back(nodep->name());
        }
    }
    string path;
    for (auto it = names.crbegin(); it != names.crend(); ++it) {
        path = VString::dot(path, ".", *it);
    }
    return path;
}

// Path of symp below the scope of rootp, or false if symp is not under it
static bool assertionRelativeScopePath(const VSymEnt* symp, const VSymEnt* rootp, string& path) {
    std::vector<string> names;
    for (; symp && symp != rootp; symp = symp->parentp()) {
        const AstNode* const nodep = symp->nodep();
        if (VN_IS(nodep, Cell) || VN_IS(nodep, GenBlock) || VN_IS(nodep, NodeBlock)
            || VN_IS(nodep, NodeFTask)) {
            if (!nodep->name().empty()) names.push_back(nodep->name());
        }
    }
    if (!symp) return false;
    path.clear();
    for (auto it = names.crbegin(); it != names.crend(); ++it) {
        path = VString::dot(path, ".", *it);
    }
    return true;
}

//######################################################################
// Record the named block or function/task, or module, above each named block and function/task

class LinkDotLexicalAboveVisitor final : public VNVisitorConst {
    // Named node or module above each named node, as LinkDotLexicalPaths::m_aboveps
    std::unordered_map<const AstNode*, const AstNode*>& m_aboveps;
    VDouble0& m_statSteps;  // Named nodes recorded, as LinkDotLexicalPaths::m_statSteps
    const AstNode* m_abovep = nullptr;  // Named node or module above

public:
    // Whether nodep is a named block or a function/task, a scope of a path
    static bool isNamed(const AstNode* nodep) {
        return VN_IS(nodep, NodeFTask) || (VN_IS(nodep, NodeBlock) && !nodep->name().empty());
    }

private:
    void visit(AstNodeModule* nodep) override {
        VL_RESTORER(m_abovep);
        m_abovep = nodep;
        iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override {
        if (!isNamed(nodep)) {
            iterateChildrenConst(nodep);
            return;
        }
        ++m_statSteps;
        m_aboveps.emplace(nodep, m_abovep);
        VL_RESTORER(m_abovep);
        m_abovep = nodep;
        iterateChildrenConst(nodep);
    }

public:
    LinkDotLexicalAboveVisitor(AstNetlist* netlistp,
                               std::unordered_map<const AstNode*, const AstNode*>& aboveps,
                               VDouble0& statSteps)
        : m_aboveps{aboveps}
        , m_statSteps{statSteps} {
        iterateConst(netlistp);
    }
};

//######################################################################
// The instance prefixes of dotted paths of disable targets: the part before the names of the
// named nodes above the target within its module. Those are recorded once for the design, at the
// first dotted target, as walking up past the nodes before each would take time quadratic in the
// number of targets. The nodes recorded are freed only by pushDeletep, after
// LinkDotResolveVisitor.

class LinkDotLexicalPaths final {
    // See LinkDotLexicalAboveVisitor
    std::unordered_map<const AstNode*, const AstNode*> m_aboveps;
    bool m_recorded = false;  // m_aboveps made
    VDouble0 m_statSteps;  // Named nodes recorded and matched

public:
    ~LinkDotLexicalPaths() {
        V3Stats::addStatSum("LinkDot, Disable target lexical path nodes walked", m_statSteps);
    }
    // The part of dotted path targetPath of targetp before the names of the named nodes above
    // targetp within its module, and of targetp if named, from the outermost, joined by dots,
    // or empty if it does not end with them after a dot
    string instancePrefix(const AstNode* const targetp, const string& targetPath) {
        if (!m_recorded) {
            m_recorded = true;
            LinkDotLexicalAboveVisitor{v3Global.rootp(), m_aboveps, m_statSteps};
        }
        size_t end = targetPath.size();
        bool matched = false;
        const AstNode* curp = targetp;
        while (curp && !VN_IS(curp, NodeModule)) {
            const auto it = m_aboveps.find(curp);
            // Every named node is recorded, none being made after the first dotted target
            UASSERT_OBJ(it != m_aboveps.end() || !LinkDotLexicalAboveVisitor::isNamed(curp), curp,
                        "Named disable target not recorded");
            if (it == m_aboveps.end()) return "";
            ++m_statSteps;
            const string& name = curp->name();
            if (end <= name.size() || targetPath[end - name.size() - 1] != '.'
                || targetPath.compare(end - name.size(), name.size(), name) != 0) {
                return "";
            }
            end -= name.size() + 1;
            matched = true;
            curp = it->second;
        }
        return matched ? targetPath.substr(0, end) : "";
    }
};
static string targetInstancePath(LinkDotLexicalPaths& lexicalPaths, AstNode* const targetp,
                                 const string& targetPath) {
    // Only a dotted path may name an instance
    if (targetPath.find('.') == string::npos) return "";
    return lexicalPaths.instancePrefix(targetp, targetPath);
}

// ######################################################################
//  Matcher classes (for suggestion matching)

class LinkNodeMatcherClassOrPackage final : public VNodeMatcher {
public:
    bool nodeMatch(const AstNode* nodep) const override {
        return VN_IS(nodep, Class) || VN_IS(nodep, Package);
    }
};
class LinkNodeMatcherFTask final : public VNodeMatcher {
public:
    bool nodeMatch(const AstNode* nodep) const override { return VN_IS(nodep, NodeFTask); }
};
class LinkNodeMatcherModport final : public VNodeMatcher {
public:
    bool nodeMatch(const AstNode* nodep) const override { return VN_IS(nodep, Modport); }
};
class LinkNodeMatcherProd final : public VNodeMatcher {
public:
    bool nodeMatch(const AstNode* nodep) const override { return VN_IS(nodep, RSProd); }
};
class LinkNodeMatcherVar final : public VNodeMatcher {
public:
    bool nodeMatch(const AstNode* nodep) const override {
        return VN_IS(nodep, Var) || VN_IS(nodep, LambdaArgRef);
    }
};
class LinkNodeMatcherVarIO final : public VNodeMatcher {
public:
    bool nodeMatch(const AstNode* nodep) const override {
        const AstVar* const varp = VN_CAST(nodep, Var);
        if (!varp) return false;
        return varp->isIO();
    }
};
class LinkNodeMatcherVarParam final : public VNodeMatcher {
public:
    bool nodeMatch(const AstNode* nodep) const override {
        const AstVar* const varp = VN_CAST(nodep, Var);
        if (!varp) return false;
        return varp->isParam();
    }
};

string V3LinkDot::signedDotted(const string& dotted) {
    // Each index marked as "<signed>__Vwrap<unsigned>" as its signed value
    string result = dotted;
    const string marker = wrapMarker();
    for (size_t pos; (pos = result.find(marker)) != string::npos;) {
        result.erase(pos, result.find("__KET__", pos) - pos);
    }
    return result;
}

//######################################################################
// LinkDot state, as a visitor of each AstNode

class LinkDotState final {
    // NODE STATE
    // Cleared on Netlist
    //  AstNodeModule::user1p()         // VSymEnt*.      Last symbol created for this node
    //  AstPin::user1p()                // VSymEnt*.      Scope of a defparam, for its value
    //  AstNodeModule::user2()          // uint64_t.      Currently processing for recursion
    //                                                    check, PROCESSING_PATH_BOUND if within
    //                                                    a path-bound instance
    //  ...  Note maybe more than one, as can be multiple hierarchy places
    //  AstVarScope::user2p()           // AstVarScope*.  Base alias for AstInline of this signal
    //  AstAssignW::user2()             // bool.          Created for aliases handling.
    //  ... Don't replace var refs if set
    //  AstVar::user2p()                // AstFTask*.     If a function variable, the task
    //                                                    that links to the variable
    //  AstVar::user4()                 // bool.          True if port set for this variable
    //  AstNodeBlock::user4()           // bool.          Did name processing
    //  AstNodeModule::user4()          // bool.          Live module
    const VNUser1InUse m_inuser1;
    const VNUser2InUse m_inuser2;
    const VNUser4InUse m_inuser4;

public:
    // TYPES
    // An interface port and modport, through which an out-of-block export body names the
    // modport's expression ports
    struct ExportBody final {
        std::string portName;
        AstModport* modportp;
    };
    // ENUMS
    // In order of priority, compute first ... compute last
    enum SAMNum : uint8_t { SAMN_MODPORT, SAMN_IFTOP, SAMN__MAX };  // Values for m_scopeAliasMap

private:
    // TYPES
    using ScopeAliasMap = std::unordered_map<VSymEnt*, VSymEnt*>;
    using IfaceModSyms = std::vector<std::pair<AstIface*, VSymEnt*>>;
    using VarAliases = std::vector<std::pair<AstAlias*, VSymEnt*>>;

    static LinkDotState* s_errorThisp;  // Last self, for error reporting only

    // MEMBERS
    VSymGraph m_syms;  // Symbol table by hierarchy
    VSymGraph m_mods;  // Symbol table of all module names
    VSymEnt* m_dunitEntp = nullptr;  // $unit entry
    string m_dottedFound;  // Path findDotted last found, see dottedFound
    std::unordered_set<string> m_wrapWarned;  // Locations and names warned by wrappedIdent
    VSymEnt* m_packageEntp = nullptr;  // Root of global package names
    std::multimap<std::string, VSymEnt*>
        m_nameScopeSymMap;  // Map of scope referenced by non-pretty textual name
    std::set<std::pair<const AstNode*, std::string>>
        m_implicitNameSet;  // For [module/genblock][signalname] if we can implicitly create it
    std::unordered_set<const AstNodeModule*> m_vifOnlyIfaces;  // See vifOnly
    std::array<ScopeAliasMap, SAMN__MAX> m_scopeAliasMap;  // Map of <lhs,rhs> aliases
    std::vector<VSymEnt*> m_ifaceVarSyms;  // List of AstIfaceRefDType's to be imported
    std::vector<VSymEnt*> m_shadowingSyms;  // Generate blocks that replaced a same-named one
    VDouble0 m_statAlternativesLinked;  // Statistic tracking same-named entries linked
    // Looking up an assertion control target, see markUpwardEscapes
    bool m_assertCtlLookup = false;
    // Each instance of a module, as modp->user1p() keeps only the last
    std::unordered_map<const AstNodeModule*, std::vector<VSymEnt*>> m_modInstSyms;
    std::unordered_set<const AstIface*> m_virtIfaceps;  // Interfaces with a virtual reference
    std::unordered_set<const AstIface*> m_virtIfaceWarnedps;  // Warned about a reference out
    // Symbols of modport expression ports that may not be written, see readOnlyModportSym
    std::unordered_set<const VSymEnt*> m_readOnlyExprPortSyms;
    // Block holding an out-of-block export body -> its interface port's name and modport
    std::unordered_map<const AstNodeBlock*, ExportBody> m_exportBodies;
    IfaceModSyms m_ifaceModSyms;  // List of AstIface+Symbols to be processed
    // Defparam -> the symbol of its scope in each instance of its module
    std::unordered_map<const AstDefParam*, std::vector<VSymEnt*>> m_defParamInstScopes;
    // Cell -> its symbol in each instance of its module
    std::unordered_map<const AstCell*, std::vector<const VSymEnt*>> m_cellInstSyms;
    // Symbol of every elaborated instance of each module, for assertion control targets
    std::unordered_map<const AstNodeModule*, std::vector<VSymEnt*>> m_modInstanceSyms;
    std::set<const AstVar*> m_ownDefparamVars;  // Set by a defparam in their scope
    // Defparam -> scope of each instance of it, until LinkDotParamVisitor checks its target
    std::unordered_map<const AstDefParam*, std::vector<VSymEnt*>> m_defParamScopes;
    std::vector<AstCell*> m_topIfaceCellps;  // Dummy cells of top level interfaces
    struct ForceConnectionError final {
        FileLine* m_pinFlp;  // Original DATA connection site
        VForcePin m_status;  // Reason the connection cannot share a force domain
    };
    // Keyed by the original formal in a concrete scope, not the canonical alias.
    std::unordered_map<const AstVarScope*, ForceConnectionError> m_forceConnectionErrors;
    VarAliases m_varAliases;  // Variable aliases and their enclosing scopes
    std::vector<const AstVarScope*> m_forceConnectionOrder;  // Joined errors as found
    // Each error by the root of its scoped formal's alias set: ports joined into one net share
    // the connection, so a force through any of them reaches it
    std::unordered_map<const AstVarScope*, const ForceConnectionError*> m_forceRootErrors;
    bool m_forceRootErrorsBuilt = false;  // m_forceRootErrors holds every joined error
    const VLinkDotStep m_step;  // Operational step
    // Per class, whether a base class may declare each name baseMayDeclare has looked up
    std::unordered_map<const AstClass*, std::unordered_map<std::string, bool>> m_baseMayDeclare;
    VDouble0 m_statBaseMayDeclare;  // Statistic tracking classes searched by baseMayDeclare
    std::unique_ptr<LinkDotAssertCtlSites> m_assertCtlSitesp;  // Parameter-elaborated sites

public:
    // METHODS

    void addForceConnectionError(const AstVarScope* vscp, const AstPin* pinp) {
        const bool inserted
            = m_forceConnectionErrors
                  .emplace(vscp, ForceConnectionError{pinp->fileline(), pinp->forcePin()})
                  .second;
        UASSERT_OBJ(inserted, pinp, "Duplicate force connection for scoped formal");
        UASSERT_OBJ(!m_forceRootErrorsBuilt, pinp, "Force connection after first check");
        if (pinp->forcePinJoined()) m_forceConnectionOrder.push_back(vscp);
    }
    static const AstVarScope* aliasRootp(const AstVarScope* vscp) {
        while (vscp->user2p() && vscp->user2p() != vscp) vscp = VN_AS(vscp->user2p(), VarScope);
        return vscp;
    }
    void checkForceConnection(const AstVarScope* vscp, const AstNodeVarRef* refp) {
        if (!m_forceRootErrorsBuilt) {
            m_forceRootErrorsBuilt = true;
            // The first error found reports a set holding several, independent of map order
            for (const AstVarScope* const errVscp : m_forceConnectionOrder) {
                m_forceRootErrors.emplace(aliasRootp(errVscp),
                                          &m_forceConnectionErrors.at(errVscp));
            }
        }
        const auto ownIt = m_forceConnectionErrors.find(vscp);
        const auto it = m_forceRootErrors.find(aliasRootp(vscp));
        if (ownIt == m_forceConnectionErrors.end() && it == m_forceRootErrors.end()) return;
        const ForceConnectionError& error
            = it != m_forceRootErrors.end() ? *it->second : ownIt->second;
        refp->v3warn(E_UNSUPPORTED, "Unsupported: Force/release of inout port "
                                        << AstNode::prettyNameQ(vscp->scopep()->name() + "."
                                                                + vscp->varp()->name())
                                        << (error.m_status == VForcePin::UNSUPPORTED_CONNECTION
                                                ? " not connected as one plain net."
                                                : " left unconnected with local drivers.")
                                        << '\n'
                                        << refp->warnContextPrimary() << '\n'
                                        << error.m_pinFlp->warnOther()
                                        << "... Inout port connection.\n"
                                        << error.m_pinFlp->warnContextSecondary());
    }

    void dumpSelf(const string& nameComment, bool force = false) {
        if (debug() >= 6 || dumpLevel() >= 6 || force) {
            const string filename = v3Global.debugFilename(nameComment) + ".txt";
            UINFO(4, "Dumping " << filename);
            const std::unique_ptr<std::ofstream> logp{V3File::new_ofstream(filename)};
            if (logp->fail()) v3fatal("Can't write file: " << filename);
            std::ostream& os = *logp;
            // TODO the symbol table has node pointers which may be
            // dangling, as we call deleteTree in these visitors without
            // pushing for later deletion (or deleting from the symbol table)
            // So, only completely safe to call this when under --debug or --debug-leak.
            m_syms.dumpSelf(os);
            bool first = true;
            for (int samn = 0; samn < SAMN__MAX; ++samn) {
                if (!m_scopeAliasMap[samn].empty()) {
                    if (first) os << "\nScopeAliasMap:\n";
                    first = false;
                    for (ScopeAliasMap::iterator it = m_scopeAliasMap[samn].begin();
                         it != m_scopeAliasMap[samn].end(); ++it) {
                        // left side is what we will import into
                        os << "\t" << samn << "\t" << it->first << " ("
                           << it->first->nodep()->typeName() << ") <- " << it->second << " "
                           << it->second->nodep() << '\n';
                    }
                }
            }
        }
    }
    static void preErrorDumpHandler() {
        if (s_errorThisp) s_errorThisp->preErrorDump();
    }
    void preErrorDump() {
        static bool s_diddump = false;
        if (!s_diddump && dumpTreeLevel()) {
            s_diddump = true;
            dumpSelf("linkdot-preerr", true);
            v3Global.rootp()->dumpTreeFile(v3Global.debugFilename("linkdot-preerr.tree"));
        }
    }

    // CONSTRUCTORS
    LinkDotState(AstNetlist* rootp, VLinkDotStep step)
        : m_syms{rootp}
        , m_mods{rootp}
        , m_step{step} {
        UINFO(4, __FUNCTION__ << ": ");
        s_errorThisp = this;
        V3Error::errorExitCb(preErrorDumpHandler);  // If get error, dump self
        readModNames();
    }
    ~LinkDotState() {
        V3Error::errorExitCb(nullptr);
        s_errorThisp = nullptr;
        for (AstCell* const cellp : m_topIfaceCellps) VL_DO_DANGLING(cellp->deleteTree(), cellp);
    }

    // ACCESSORS
    VSymGraph* symsp() { return &m_syms; }
    VDouble0 statAlternativesLinked() const { return m_statAlternativesLinked; }
    VarAliases& varAliases() { return m_varAliases; }
    int stepNumber() const { return static_cast<int>(m_step); }
    bool forPrimary() const { return m_step == LDS_PRIMARY; }
    // Whether 'modp' is a template V3Param kept after an error; its contents are not elaborated,
    // and only an unelaborated template, also kept after the error, refers to it
    bool keptTemplate(const AstNodeModule* modp) const {
        return !forPrimary() && V3Error::errorCount() && modp->parameterizedTemplate();
    }
    void defParamInstScope(const AstDefParam* nodep, VSymEnt* symp) {
        m_defParamInstScopes[nodep].push_back(symp);
    }
    void cellInstSym(const AstCell* nodep, const VSymEnt* symp) {
        m_cellInstSyms[nodep].push_back(symp);
    }
    const std::vector<const VSymEnt*>& cellInstSyms(const AstCell* nodep) {
        return m_cellInstSyms[nodep];
    }
    // Return the scopes of nodep in the instances of its module, and forget them
    std::vector<VSymEnt*> takeDefParamInstScopes(const AstDefParam* nodep) {
        const auto it = m_defParamInstScopes.find(nodep);
        if (it == m_defParamInstScopes.end()) return {};
        std::vector<VSymEnt*> scopes = std::move(it->second);
        m_defParamInstScopes.erase(it);
        return scopes;
    }
    void ownDefparamVarAdd(const AstVar* varp) { m_ownDefparamVars.emplace(varp); }
    void defParamScope(const AstDefParam* nodep, VSymEnt* symp) {
        m_defParamScopes[nodep].push_back(symp);
    }
    // Move the scopes of nodep's instances to scopesr, and forget them
    void takeDefParamScopes(const AstDefParam* nodep, std::vector<VSymEnt*>& scopesr) {
        const auto it = m_defParamScopes.find(nodep);
        if (it == m_defParamScopes.end()) return;
        scopesr = std::move(it->second);
        m_defParamScopes.erase(it);
    }
    // Generate block sharing a name with an alternative in its scope (see linkShadowed)
    static bool isGenAlt(const VSymEnt* symp) {
        if (!VN_IS(symp->nodep(), GenBlock)) return false;
        const VSymEnt* const shadowedp = symp->shadowedp();
        return (shadowedp && shadowedp->parentp() == symp->parentp())
               || symp->parentp()->findIdFlatNoRef(symp->nodep()->name()) != symp;
    }
    bool ownDefparamVar(const AstVar* varp) const { return m_ownDefparamVars.count(varp); }
    bool forParamed() const { return m_step == LDS_PARAMED; }
    void indexAssertCtlSites(AstNetlist* rootp) {
        if (forParamed()
            && (v3Global.opt.hierAssertCtl() || rootp->exists([](const AstAssertCtl* ctlp) {
                   return ctlp->argsp() != nullptr;
               }))) {
            m_assertCtlSitesp = std::make_unique<LinkDotAssertCtlSites>(rootp);
        }
    }
    LinkDotAssertCtlSites& assertCtlSites() const { return *m_assertCtlSitesp; }
    void attachAssertCtlSites() {
        if (m_assertCtlSitesp) m_assertCtlSitesp->attach();
    }
    bool forScopeCreation() const { return m_step == LDS_SCOPED; }
    void addVirtIface(const AstIface* ifacep) { m_virtIfaceps.insert(ifacep); }
    // Whether to warn about a reference out of a virtual interface's interface, once each
    bool virtIfaceWarnOnce(const AstIface* ifacep) {
        return m_virtIfaceWarnedps.insert(ifacep).second;
    }
    bool isVirtIface(const AstNodeModule* modp) const {
        const AstIface* const ifacep = VN_CAST(modp, Iface);
        return ifacep && m_virtIfaceps.count(ifacep);
    }
    const std::vector<VSymEnt*>& modInstSyms(const AstNodeModule* modp) {
        return m_modInstSyms[modp];
    }

    // METHODS
    static bool isNestedProgram(const AstNode* nodep) {
        const AstGenBlock* const blockp = VN_CAST(nodep, GenBlock);
        return blockp && blockp->program();
    }
    static string nodeTextType(AstNode* nodep) {
        if (const AstVar* const varp = VN_CAST(nodep, Var)) {
            if (varp->isIO() || varp->isIfaceRef()) {
                return "port";
            } else if (varp->isGParam()) {
                return "parameter";
            } else if (varp->varType() == VVarType::LPARAM) {
                return "local parameter";
            } else {
                return "variable";
            }
        } else if (const AstParamTypeDType* const dtypep = VN_CAST(nodep, ParamTypeDType)) {
            if (dtypep->isGParam()) {
                return "type parameter";
            } else {
                return "local type parameter";
            }
        } else if (VN_IS(nodep, Begin)) {
            return "block";
        } else if (VN_IS(nodep, Cell)) {
            return "instance";
        } else if (VN_IS(nodep, Constraint)) {
            return "constraint";
        } else if (VN_IS(nodep, Func)) {
            return "function";
        } else if (const AstGenBlock* const blockp = VN_CAST(nodep, GenBlock)) {
            return blockp->program() ? "program" : "generate block";
        } else if (VN_IS(nodep, Iface)) {
            return "interface";
        } else if (VN_IS(nodep, RSProd)) {
            return "randsequence production";
        } else if (VN_IS(nodep, Task)) {
            return "task";
        } else {
            return nodep->prettyTypeNameQ();
        }
    }

    AstNodeModule* findModuleSym(const string& modName) {
        const VSymEnt* const foundp = m_mods.rootp()->findIdFallback(modName);
        return foundp ? VN_AS(foundp->nodep(), NodeModule) : nullptr;
    }
    void readModNames() {
        // Look at all modules, and store pointers to all module names
        for (AstNodeModule* const nodep : v3Global.rootp()->modulespList()) {
            if (VN_IS(nodep, Package)) continue;
            // The default specialization keeps the original definition name.
            if (nodep->dead() && nodep->parameterizedTemplate()) continue;
            m_mods.rootp()->insert(nodep->name(), new VSymEnt{&m_mods, nodep});
        }
    }

    VSymEnt* rootEntp() const { return m_syms.rootp(); }
    VSymEnt* dunitEntp() const { return m_dunitEntp; }
    VSymEnt* packageEntp() const { return m_packageEntp; }
    // Return if an instance, or the variable of an interface instance, is from a bind to an
    // instance path
    static bool isPathBound(const AstNode* nodep) {
        const AstVar* const varp = VN_CAST(nodep, Var);
        const AstIfaceRefDType* const dtypep
            = varp && varp->isIfaceParent()
                  ? VN_CAST(varp->childDTypep()->elemDTypep(), IfaceRefDType)
                  : nullptr;
        const AstCell* const cellp = dtypep ? dtypep->cellp() : VN_CAST(nodep, Cell);
        return cellp && cellp->pathBind();
    }
    void checkDuplicate(VSymEnt* lookupSymp, AstNode* nodep, const string& name) {
        // Lookup the given name under current symbol table
        // Insert if not found
        // Report error if there's a duplicate
        //
        // Note we only check for conflicts at the same level; it's ok if one block hides another
        // We also wouldn't want to not insert it even though it's lower down

        const VSymEnt* const foundp = lookupSymp->findIdFlat(name);
        AstNode* const fnodep = foundp ? foundp->nodep() : nullptr;
        if (!fnodep) {
            // Not found, will add in a moment.
            if (forPrimary() && VSymEnt::checkSimilarname(nodep)) {
                const VSymEnt* const altp = lookupSymp->findSimilarIdFlat(name);
                if (altp) {
                    nodep->v3warn(SIMILARNAME, "Declaration overlaps another with different case: "
                                                   << nodep->prettyNameQ() << '\n'
                                                   << nodep->warnContextPrimary() << '\n'
                                                   << altp->nodep()->warnOther()
                                                   << "... Location of original declaration\n"
                                                   << altp->nodep()->warnContextSecondary());
                }
            }
        } else if (nodep == fnodep) {  // Already inserted.
            // Good.
        } else if (foundp->imported()) {  // From package
            // We don't throw VARHIDDEN as if the import is later the symbol
            // table's import wouldn't warn
        } else if (forPrimary() && VN_IS(nodep, GenBlock) && !isNestedProgram(nodep)
                   && (VN_IS(fnodep, Begin) || VN_IS(fnodep, GenBlock))
                   && !isNestedProgram(fnodep)) {
            // Begin: ... blocks often replicate under genif/genfor, so
            // suppress duplicate checks.  See t_gen_forif.v for an example.
        } else if (forPrimary() && isPathBound(nodep) && isPathBound(fnodep)) {
            // Instances bound with one name into iterations of a generate loop, which is not
            // unrolled yet, are under exclusive generate ifs (see V3LinkCells), so only check
            // those V3Param keeps
        } else {
            UINFO(4, "name " << name);  // Not always same as nodep->name
            UINFO(4, "Var1 " << nodep);
            UINFO(4, "Var2 " << fnodep);
            // Quote the node's own name as for messages, if it is the symbol's
            const string nameQ
                = fnodep->name() == name ? fnodep->prettyNameQ() : AstNode::prettyNameQ(name);
            if (nodep->type() == fnodep->type()) {
                nodep->v3error("Duplicate declaration of "
                               << nodeTextType(fnodep) << ": " << nameQ << '\n'
                               << nodep->warnContextPrimary() << '\n'
                               << fnodep->warnOther() << "... Location of original declaration\n"
                               << fnodep->warnContextSecondary());
                nodep->declTokenNumSetMin(0);  // Disable checking forward typedefs
                fnodep->declTokenNumSetMin(0);  // Disable checking forward typedefs
            } else if (isNestedProgram(nodep) || isNestedProgram(fnodep)) {
                nodep->v3error(ucfirst(nodeTextType(nodep))
                               << " has the same name as " << nodeTextType(fnodep) << ": " << nameQ
                               << " (IEEE 1800-2023 3.13).\n"
                               << nodep->warnContextPrimary() << '\n'
                               << fnodep->warnOther() << "... Location of original declaration\n"
                               << fnodep->warnContextSecondary());
            } else {
                nodep->v3error("Unsupported in C: "
                               << ucfirst(nodeTextType(nodep)) << " has the same name as "
                               << nodeTextType(fnodep) << ": " << nameQ << '\n'
                               << nodep->warnContextPrimary() << '\n'
                               << fnodep->warnOther() << "... Location of original declaration\n"
                               << fnodep->warnContextSecondary());
            }
        }
    }
    void insertDUnit(AstNetlist* nodep) {
        // $unit on top scope
        VSymEnt* const symp = new VSymEnt{&m_syms, nodep};
        UINFO(9, "      INSERTdunit se" << cvtToHex(symp));
        symp->parentp(rootEntp());  // Needed so backward search can find name of top module
        symp->fallbackp(nullptr);
        rootEntp()->insert("$unit ", symp);  // Space so can never name conflict with user code
        //
        UASSERT_OBJ(!m_dunitEntp, nodep, "Call insertDUnit only once");
        m_dunitEntp = symp;
        m_packageEntp = new VSymEnt{&m_syms, nodep};
        m_packageEntp->parentp(rootEntp());
        m_packageEntp->fallbackp(dunitEntp());
        rootEntp()->insert("$packages ", m_packageEntp);
    }
    // When an upward reference resolves to different targets from different instances of its
    // module, mark each module it resolves outside of, so V3Param specializes them per context.
    // Not for assertion control targets, which are resolved from each instance instead.
    void markUpwardEscapes(AstNodeModule* modp, const string& ident, const string& altIdent) {
        std::vector<AstNodeModule*> escapedModps{modp};
        std::set<const AstNode*> targetps;
        for (VSymEnt* const instSymp : m_modInstSyms[modp]) {
            for (VSymEnt* symp = instSymp->parentp(); symp; symp = symp->parentp()) {
                const AstCell* const cellp = VN_CAST(symp->nodep(), Cell);
                if (cellp && cellp->modp()->origName() == ident) {
                    targetps.insert(cellp);
                    break;
                } else if (VSymEnt* const foundp = findWithAltFallback(symp, ident, altIdent)) {
                    targetps.insert(foundp->nodep());
                    break;
                }
                if (cellp) escapedModps.push_back(cellp->modp());
            }
        }
        if (targetps.size() < 2) return;
        for (AstNodeModule* const escModp : escapedModps) escModp->hasUpwardRef(true);
    }
    VSymEnt* insertTopCell(AstNodeModule* nodep, const string& scopename) {
        // Only called on the module at the very top of the hierarchy
        VSymEnt* const symp = new VSymEnt{&m_syms, nodep};
        UINFO(9, "      INSERTtop se" << cvtToHex(symp) << "  " << scopename << " " << nodep);
        symp->parentp(rootEntp());  // Needed so backward search can find name of top module
        symp->fallbackp(dunitEntp());  // Needed so can find $unit stuff
        nodep->user1p(symp);
        m_modInstanceSyms[nodep].push_back(symp);
        checkDuplicate(rootEntp(), nodep, nodep->origName());
        rootEntp()->insert(nodep->origName(), symp);
        if (forScopeCreation()) m_nameScopeSymMap.emplace(scopename, symp);
        return symp;
    }
    // Keep the dummy cell of a top level interface, which its symbol refers to
    void keepTopIfaceCell(AstCell* nodep) { m_topIfaceCellps.push_back(nodep); }
    VSymEnt* insertTopIface(AstCell* nodep, const string& scopename) {
        VSymEnt* const symp = new VSymEnt{&m_syms, nodep};
        UINFO(9, "      INSERTtopiface se" << cvtToHex(symp) << "  " << scopename << " " << nodep);
        symp->parentp(rootEntp());  // Needed so backward search can find name of top module
        symp->fallbackp(dunitEntp());  // Needed so can find $unit stuff
        nodep->user1p(symp);
        // The dummy cell visit installs the populated occurrence for caller lookup.
        if (nodep->modp()) nodep->modp()->user1p(symp);
        checkDuplicate(rootEntp(), nodep, nodep->origName());
        rootEntp()->insert(nodep->origName(), symp);
        if (forScopeCreation()) m_nameScopeSymMap.emplace(scopename, symp);
        return symp;
    }
    VSymEnt* insertCell(VSymEnt* abovep, VSymEnt* modSymp, AstCell* nodep,
                        const string& scopename) {
        UASSERT_OBJ(abovep, nodep, "Null symbol table inserting node");
        VSymEnt* const symp = new VSymEnt{&m_syms, nodep};
        UINFO(9, "      INSERTcel se" << cvtToHex(symp) << "  " << scopename << " above=se"
                                      << cvtToHex(abovep) << " mods=se" << cvtToHex(modSymp)
                                      << " node=" << nodep);
        symp->parentp(abovep);
        symp->fallbackp(dunitEntp());  // Needed so can find $unit stuff
        nodep->user1p(symp);
        if (nodep->modp()) {
            nodep->modp()->user1p(symp);
            m_modInstanceSyms[nodep->modp()].push_back(symp);
        }
        checkDuplicate(abovep, nodep, nodep->origName());
        abovep->reinsert(nodep->origName(), symp);
        if (nodep->modp() && !forScopeCreation()) m_modInstSyms[nodep->modp()].push_back(symp);
        if (forScopeCreation() && abovep != modSymp && !modSymp->findIdFlat(nodep->name())) {
            // If it's foo_DOT_bar, we need to be able to find it under "foo_DOT_bar" too.
            // Duplicates are possible, as until resolve generates might
            // have 2 same cells under an if
            modSymp->reinsert(nodep->name(), symp);
        }
        if (forScopeCreation()) m_nameScopeSymMap.emplace(scopename, symp);
        return symp;
    }
    const std::vector<VSymEnt*>& moduleInstanceSyms(const AstNodeModule* modp) {
        return m_modInstanceSyms[modp];
    }
    void insertInstanceSym(const AstNodeModule* modp, VSymEnt* symp) {
        m_modInstanceSyms[modp].push_back(symp);
    }
    void insertMap(VSymEnt* symp, const string& scopename) {
        if (forScopeCreation()) m_nameScopeSymMap.emplace(scopename, symp);
    }

    VSymEnt* insertInline(VSymEnt* abovep, VSymEnt* modSymp, AstCellInline* nodep,
                          const string& basename) {
        // A fake point in the hierarchy, corresponding to a named block flattened by V3Begin.
        // Names are looked up in the module with the block's flattened prefix.
        UASSERT_OBJ(abovep, nodep, "Null symbol table inserting node");
        VSymEnt* const symp = new VSymEnt{&m_syms, nodep};
        UINFO(9, "      INSERTinl se" << cvtToHex(symp) << "  " << basename << " above=se"
                                      << cvtToHex(abovep) << " mods=se" << cvtToHex(modSymp)
                                      << " node=" << nodep);
        symp->parentp(abovep);
        symp->fallbackp(modSymp);
        symp->symPrefix(nodep->name() + "__DOT__");
        nodep->user1p(symp);
        checkDuplicate(abovep, nodep, nodep->name());
        abovep->reinsert(basename, symp);
        if (abovep != modSymp && !modSymp->findIdFlat(nodep->name())) {
            // If it's foo_DOT_bar, we need to be able to find it under that too.
            modSymp->reinsert(nodep->name(), symp);
        }
        return symp;
    }
    VSymEnt* insertBlock(VSymEnt* abovep, const string& name, AstNode* nodep,
                         AstNodeModule* classOrPackagep) {
        // A fake point in the hierarchy, corresponding to a begin or function/task block
        // After we remove begins these will go away
        // Note we fallback to the symbol table of the parent, as we want to find variables there
        // However, cells walk the graph, so cells will appear under the begin/ftask itself
        UASSERT_OBJ(abovep, nodep, "Null symbol table inserting node");
        VSymEnt* const symp = new VSymEnt{&m_syms, nodep};
        UINFO(9, "      INSERTblk se" << cvtToHex(symp) << "  above=se" << cvtToHex(abovep)
                                      << " pkg=" << cvtToHex(classOrPackagep)
                                      << "  node=" << nodep);
        symp->parentp(abovep);
        symp->classOrPackagep(classOrPackagep);
        symp->fallbackp(abovep);
        nodep->user1p(symp);
        if (name != "") checkDuplicate(abovep, nodep, name);
        // Duplicates are possible, as until resolve generates might have 2 same cells under an if
        VSymEnt* const replacedp = abovep->reinsert(name, symp);
        if (replacedp && VN_IS(nodep, GenBlock) && VN_IS(replacedp->nodep(), GenBlock)) {
            symp->shadowedp(replacedp);
            m_shadowingSyms.push_back(symp);
        }
        return symp;
    }
    void linkShadowed() {
        // Only from the newest block of each chain, as that links the blocks it replaced too
        std::unordered_set<const VSymEnt*> replacedps;
        replacedps.reserve(m_shadowingSyms.size());
        for (const VSymEnt* const headp : m_shadowingSyms) replacedps.insert(headp->shadowedp());
        for (VSymEnt* const headp : m_shadowingSyms) {
            if (!replacedps.count(headp)) linkAlternatives(ownChain(headp));
        }
    }
    static std::vector<VSymEnt*> ownChain(VSymEnt* symp) {
        // Entry and the same-named generate blocks it replaced within the same table
        std::vector<VSymEnt*> chain;
        for (VSymEnt* curp = symp; curp && curp->parentp() == symp->parentp();
             curp = curp->shadowedp()) {
            chain.push_back(curp);
        }
        return chain;
    }
    void linkAlternatives(const std::vector<VSymEnt*>& altps) {
        // Chain same-named entries of generate alternatives, newest first, and recursively
        // their same-named children, so a dotted path through any alternative resolves
        m_statAlternativesLinked += altps.size();
        for (size_t i = 0; i + 1 < altps.size(); ++i) altps[i]->shadowedp(altps[i + 1]);
        std::map<string, std::vector<VSymEnt*>> childps;
        for (VSymEnt* const altp : altps) {
            for (const auto& it : *altp) {
                if (it.second->parentp() != altp) continue;  // Imported or aliased
                for (VSymEnt* const childp : ownChain(it.second)) {
                    childps[it.first].push_back(childp);
                }
            }
        }
        for (const auto& it : childps) {
            if (it.second.size() > 1) linkAlternatives(it.second);
        }
    }
    VSymEnt* insertSym(VSymEnt* abovep, const string& name, AstNode* nodep,
                       AstNodeModule* classOrPackagep) {
        UASSERT_OBJ(abovep, nodep, "Null symbol table inserting node");
        VSymEnt* const symp = new VSymEnt{&m_syms, nodep};
        UINFO(9, "      INSERTsym se" << cvtToHex(symp) << "  name='" << name << "' above=se"
                                      << cvtToHex(abovep) << " pkg=" << cvtToHex(classOrPackagep)
                                      << "  node=" << nodep);
        // We don't remember the ent associated with each node, because we
        // need a unique scope entry for each instantiation
        symp->classOrPackagep(classOrPackagep);
        symp->parentp(abovep);
        symp->fallbackp(abovep);
        nodep->user1p(symp);
        checkDuplicate(abovep, nodep, name);
        // Variables have no declaration order check, so need one for IEEE 1800-2023 26.3.
        // Not in $unit, whose imports are not checked (see visit(AstPackageImport*))
        symp->hidesWildcard(VN_IS(nodep, Var) && abovep != dunitEntp()
                            && abovep->wildImportable(name));
        abovep->reinsert(name, symp);
        return symp;
    }
    static bool existsNodeSym(AstNode* nodep) { return nodep->user1p() != nullptr; }
    static VSymEnt* getNodeSym(AstNode* nodep) {
        // Don't use this in ResolveVisitor, as we need to pick up the proper
        // reference under each SCOPE
        VSymEnt* const symp = nodep->user1u().toSymEnt();
        UASSERT_OBJ(symp, nodep, "Module/etc never assigned a symbol entry?");
        return symp;
    }
    VSymEnt* getScopeSym(AstScope* nodep) {
        const auto it = m_nameScopeSymMap.find(nodep->name());
        UASSERT_OBJ(it != m_nameScopeSymMap.end(), nodep,
                    "Scope never assigned a symbol entry '" << nodep->name() << "'");
        return it->second;
    }
    void implicitOkAdd(const AstNode* nodep, const string& varname) {
        // Mark the given variable name as being allowed to be implicitly declared in the given
        // module or generate block
        if (nodep) {
            const auto it = m_implicitNameSet.find(std::make_pair(nodep, varname));
            if (it == m_implicitNameSet.end()) m_implicitNameSet.emplace(nodep, varname);
        }
    }
    bool implicitOk(const AstNode* nodep, const string& varname) {
        return nodep
               && (m_implicitNameSet.find(std::make_pair(nodep, varname))
                   != m_implicitNameSet.end());
    }

    // Interfaces only used as the type of virtual interfaces, not elaborated
    void vifOnlyAdd(const AstIface* nodep) { m_vifOnlyIfaces.emplace(nodep); }
    bool vifOnly(const AstNodeModule* nodep) const { return m_vifOnlyIfaces.count(nodep); }

    // Track and later recurse interface modules
    void insertIfaceModSym(AstIface* nodep, VSymEnt* symp) {
        m_ifaceModSyms.emplace_back(nodep, symp);
    }
    void computeIfaceModSyms();

    // Track and later insert interface references
    void insertIfaceVarSym(VSymEnt* symp) {  // Where sym is for a VAR of dtype IFACEREFDTYPE
        m_ifaceVarSyms.push_back(symp);
    }
    // Iface for a raw or arrayed iface; peels nested array layers for multi-dim arrays.
    static AstIfaceRefDType* ifaceRefFromArray(AstNodeDType* nodep) {
        while (nodep) {
            if (AstIfaceRefDType* const ifp = VN_CAST(nodep, IfaceRefDType)) return ifp;
            if (const AstBracketArrayDType* const arrp = VN_CAST(nodep, BracketArrayDType)) {
                nodep = arrp->subDTypep();
            } else if (const AstUnpackArrayDType* const arrp = VN_CAST(nodep, UnpackArrayDType)) {
                nodep = arrp->subDTypep();
            } else {
                return nullptr;
            }
        }
        return nullptr;
    }
    // Given a pin expression, resolve it to a live AstIface* (or nullptr).
    // Handles both simple VarRef and dotted VarXRef pin connections.
    AstIface* liveIfaceFromPinExpr(AstNode* exprp, VSymEnt* parentSymp) {
        AstVar* resolvedVarp = nullptr;
        if (AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
            resolvedVarp = refp->varp();
        } else if (AstVarXRef* const xrefp = VN_CAST(exprp, VarXRef)) {
            VSymEnt* const lookupSymp = parentSymp ? parentSymp->parentp() : nullptr;
            if (lookupSymp) {
                string baddot;
                VSymEnt* okSymp = nullptr;
                const string dotpath = xrefp->dotted() + "." + xrefp->name();
                VSymEnt* const dotSymp
                    = findDotted(xrefp->fileline(), lookupSymp, dotpath, baddot, okSymp, true);
                if (dotSymp) resolvedVarp = VN_CAST(dotSymp->nodep(), Var);
            }
        }
        AstIface* resultp = nullptr;
        if (resolvedVarp) {
            AstIfaceRefDType* const irefp = ifaceRefFromArray(resolvedVarp->subDTypep());
            if (irefp && irefp->ifaceViaCellp() && !irefp->ifaceViaCellp()->dead()) {
                resultp = irefp->ifaceViaCellp();
            }
        }
        return resultp;
    }

    // Attempt to repair a port's AstIfaceRefDType by tracing through the
    // parent cell's pin connection to find the correct live interface.
    // Returns true if repaired or already correct; false if unresolvable.
    bool repairIfaceRef(VSymEnt* varSymp, AstVar* varp, AstIfaceRefDType* ifacerefp, bool isDead) {
        // Walk up symbol-table parents to find the enclosing AstCell
        VSymEnt* parentSymp = varSymp->parentp();
        AstCell* parentCellp = nullptr;
        for (int depth = 0; parentSymp && depth < 20; ++depth) {
            if (AstCell* const cp = VN_CAST(parentSymp->nodep(), Cell)) {
                parentCellp = cp;
                break;
            }
            parentSymp = parentSymp->parentp();
        }
        if (!parentCellp) return false;
        // Scan pins to find the one connected to this port variable
        for (AstPin* const pinp : parentCellp->pinspList()) {
            if (pinp->modVarp() != varp && pinp->name() != varp->name()) continue;
            AstNode* const exprp = pinp->exprp();
            if (!exprp) return false;
            AstIface* const newIfacep = liveIfaceFromPinExpr(exprp, parentSymp);
            if (newIfacep && newIfacep != ifacerefp->ifaceViaCellp()) {
                UINFO(4, "  REPAIR-IFACE-REF var=" << varp->prettyNameQ()
                                                   << " old=" << ifacerefp->ifacep()->prettyNameQ()
                                                   << " new=" << newIfacep->prettyNameQ());
                ifacerefp->ifacep(newIfacep);
                return true;
            }
            if (newIfacep) return !isDead;  // Same interface - OK if live
            return false;
        }
        return false;
    }

    // Link the modport name of an interface reference to the Modport Node under the interface,
    // returning the modport's symbol, or nullptr after an error
    VSymEnt* linkModport(AstIfaceRefDType* ifacerefp, VSymEnt* ifaceSymp) {
        VSymEnt* const foundp = ifaceSymp->findIdFallback(ifacerefp->modportName());
        if (foundp) {
            if (AstModport* const modportp = VN_CAST(foundp->nodep(), Modport)) {
                UINFO(4, "Link Modport: " << modportp);
                ifacerefp->modportp(modportp);
                return foundp;
            }
        }
        const string suggest
            = suggestSymFallback(ifaceSymp, ifacerefp->modportName(), LinkNodeMatcherModport{});
        ifacerefp->modportFileline()->v3error(
            "Modport not found under interface "
            << ifacerefp->prettyNameQ(ifacerefp->ifaceName()) << ": "
            << ifacerefp->prettyNameQ(ifacerefp->modportName()) << '\n'
            << (suggest.empty() ? "" : ifacerefp->modportFileline()->warnMore() + suggest));
        return nullptr;
    }
    void computeIfaceVarSyms() {
        for (VSymEnt* varSymp : m_ifaceVarSyms) {
            AstVar* const varp = varSymp ? VN_AS(varSymp->nodep(), Var) : nullptr;
            UINFO(9, "  insAllIface se" << cvtToHex(varSymp) << " " << varp);
            AstIfaceRefDType* const ifacerefp = ifaceRefFromArray(varp->subDTypep());
            UASSERT_OBJ(ifacerefp, varp, "Non-ifacerefs on list!");
            if (!ifacerefp->cellp() && !ifacerefp->isVirtual() && (varp->pinNum() == 0)) {
                varp->v3error("Interface port declaration "
                              << varp->prettyNameQ() << " doesn't have corresponding port\n"
                              << varp->warnMore()
                                     + "... Perhaps intended an interface instantiation but "
                                       "are missing parenthesis (IEEE 1800-2023 25.3)?");
            }
            if (!ifacerefp->ifaceViaCellp()) {
                if (!ifacerefp->cellp()) {  // Probably a NotFoundModule, or a normal module if
                                            // made mistake
                    UINFO(1, "Associated cell " << AstNode::prettyNameQ(ifacerefp->cellName()));
                    ifacerefp->v3error("Cannot find file containing interface: "
                                       << AstNode::prettyNameQ(ifacerefp->ifaceName()));
                    continue;
                } else {
                    ifacerefp->v3fatalSrc("Unlinked interface");
                }
            } else if (varp->isIfaceRef() && !ifacerefp->cellp() && ifacerefp->ifaceViaCellp()) {
                // Port variable (cellp=null) pointing to an interface.
                // The interface may be dead (template replaced by clone) or
                // live-but-wrong (template still alive because some instances
                // use default params, but this port should point to a
                // specialized clone based on the pin connection).
                const bool isDead = ifacerefp->ifaceViaCellp()->dead();
                // A port not under a cell is of a top module, with no pin to repair from.
                // Its interface is usually dead, but not if also used as a virtual interface.
                if (varp->pinNum() && !VN_IS(varSymp->parentp()->nodep(), Cell) && forPrimary()
                    && !v3Global.opt.topIfacesSupported()) {
                    varp->v3warn(E_UNSUPPORTED,
                                 "Unsupported: Interfaced port on top level module");
                    continue;
                }
                // Attempt repair: trace through parent cell's pin to find
                // the correct live interface for this port variable
                const bool repaired = repairIfaceRef(varSymp, varp, ifacerefp, isDead);
                if (!repaired && isDead) {
                    ifacerefp->v3error(
                        "Interface " << AstNode::prettyNameQ(ifacerefp->ifaceName())
                                     << " not connected as parent's interface not connected\n"
                                     << ifacerefp->warnMore()
                                     << "... Perhaps caused by another error on the parent "
                                        "interface that needs resolving\n"
                                     << ifacerefp->warnMore()
                                     << "... Or, perhaps intended an interface instantiation but "
                                        "are missing parenthesis (IEEE 1800-2023 25.3)?");
                    continue;
                }
            } else if (keptTemplate(ifacerefp->ifaceViaCellp())
                       && !existsNodeSym(ifacerefp->ifaceViaCellp())) {
                continue;
            } else if (ifacerefp->ifaceViaCellp()->dead()
                       || !existsNodeSym(ifacerefp->ifaceViaCellp())) {
                ifacerefp->ifaceViaCellp()->v3fatalSrc(
                    "Interface referenced by virtual iface is dead. "
                    "Dead interfaces have required linking steps skipped");
            }
            VSymEnt* const ifaceSymp = getNodeSym(ifacerefp->ifaceViaCellp());
            VSymEnt* ifOrPortSymp = ifaceSymp;
            if (ifacerefp->isModport()) {
                if (VSymEnt* const foundp = linkModport(ifacerefp, ifaceSymp)) {
                    ifOrPortSymp = foundp;
                }
            }
            // Alias won't expand until interfaces and modport names are known; see notes at top
            insertScopeAlias(SAMN_IFTOP, varSymp, ifOrPortSymp);
        }
        m_ifaceVarSyms.clear();
    }

    void readOnlyExprPort(const VSymEnt* symp) { m_readOnlyExprPortSyms.emplace(symp); }
    void exportBody(const AstNodeBlock* blockp, const ExportBody& body) {
        m_exportBodies.emplace(blockp, body);
    }
    const ExportBody* exportBody(const AstNodeBlock* blockp) const {
        const auto it = m_exportBodies.find(blockp);
        return it == m_exportBodies.end() ? nullptr : &it->second;
    }
    // Whether a symbol is a port of a modport that may not be written. The symbol of a modport
    // expression port is its variable, which has no direction of its own.
    bool readOnlyModportSym(const VSymEnt* symp) const {
        if (const AstModportVarRef* const mvarp = VN_CAST(symp->nodep(), ModportVarRef)) {
            return mvarp->direction().isReadOnly();
        }
        return m_readOnlyExprPortSyms.count(symp);
    }
    void insertScopeAlias(SAMNum samn, VSymEnt* lhsp, VSymEnt* rhsp) {
        // Track and later insert scope aliases; an interface referenced by
        // a child cell connecting to that interface
        // Typically lhsp=VAR w/dtype IFACEREF, rhsp=IFACE cell
        UINFO(9, "   insertScopeAlias se" << cvtToHex(lhsp) << " se" << cvtToHex(rhsp));
        UASSERT_OBJ(
            !(VN_IS(rhsp->nodep(), Cell) && !VN_IS(VN_AS(rhsp->nodep(), Cell)->modp(), Iface)),
            rhsp->nodep(), "Got a non-IFACE alias RHS");
        m_scopeAliasMap[samn].emplace(lhsp, rhsp);
    }
    void computeScopeAliases() {
        UINFO(9, "computeIfaceAliases");
        for (int samn = 0; samn < SAMN__MAX; ++samn) {
            for (ScopeAliasMap::iterator it = m_scopeAliasMap[samn].begin();
                 it != m_scopeAliasMap[samn].end(); ++it) {
                VSymEnt* const lhsp = it->first;
                VSymEnt* srcp = lhsp;
                while (true) {  // Follow chain of aliases up to highest level non-alias
                    const auto it2 = m_scopeAliasMap[samn].find(srcp);
                    if (it2 != m_scopeAliasMap[samn].end()) {
                        srcp = it2->second;
                        continue;
                    } else {
                        break;
                    }
                }
                UINFO(9, "  iiasa: Insert alias se" << lhsp << " (" << lhsp->nodep()->typeName()
                                                    << ") <- se" << srcp << " " << srcp->nodep());
                // srcp should be an interface reference pointing to the interface we want to
                // import
                lhsp->importFromIface(srcp);
                // Allow access to objects not permissible to be listed in a modport
                if (VN_IS(srcp->nodep(), Modport)) {
                    lhsp->importFromIface(srcp->parentp(), true);
                }
            }
            // m_scopeAliasMap[samn].clear();  // Done with it, but put into debug file
        }
    }

private:
    VSymEnt* findWithAltFallback(VSymEnt* symp, const string& name, const string& altname) {
        VSymEnt* findp = symp->findIdFallback(name);
        if (findp) return findp;
        if (altname != "") {
            UINFO(8, "     alt fallback");
            findp = symp->findIdFallback(altname);
        }
        return findp;
    }

    VSymEnt* findWithAltFlat(VSymEnt* symp, const string& name, const string& altname) {
        VSymEnt* findp = symp->findIdFlatOrShadowed(name);
        if (findp) return findp;
        if (altname != "") {
            UINFO(8, "     alt flat");
            findp = symp->findIdFlatNoRef(altname);
        }
        return findp;
    }

public:
    // The innermost hierarchical block a symbol is in, or nullptr
    static const AstNodeModule* hierBlockAbovep(const VSymEnt* symp) {
        for (; symp; symp = symp->parentp()) {
            const AstNodeModule* modp = VN_CAST(symp->nodep(), NodeModule);
            if (const AstCell* const cellp = VN_CAST(symp->nodep(), Cell)) modp = cellp->modp();
            if (modp && modp->hierBlock()) return modp;
        }
        return nullptr;
    }
    // The names of the elements an identifier with indexes marked by V3LinkDot::wrapMarker may
    // name: first that of all the signed values, the value of the first marked index varying
    // first
    static std::vector<string> wrappedIdents(const string& ident) {
        std::vector<string> identps{""};
        const string marker = V3LinkDot::wrapMarker();
        size_t pos = 0;
        while (true) {
            const size_t bra = ident.find("__BRA__", pos);
            const size_t ket = bra == string::npos ? string::npos : ident.find("__KET__", bra);
            const string text
                = ident.substr(pos, (ket == string::npos ? ident.size() : bra + 7) - pos);
            for (string& identr : identps) identr += text;
            if (ket == string::npos) break;
            const string index = ident.substr(bra + 7, ket - bra - 7);
            const size_t mark = index.find(marker);
            if (mark == string::npos) {
                for (string& identr : identps) identr += index + "__KET__";
            } else {
                std::vector<string> nextps;
                for (const string& prefix : identps) {
                    nextps.push_back(prefix + index.substr(0, mark) + "__KET__");
                }
                for (const string& prefix : identps) {
                    nextps.push_back(prefix + index.substr(mark + marker.size()) + "__KET__");
                }
                identps = nextps;
            }
            pos = ket + 7;
        }
        return identps;
    }
    // The name an identifier with indexes marked by V3LinkDot::wrapMarker names, as found from
    // lookupSymp: of the signed values where they name an element, else of the values taken as
    // unsigned, with a NONSTD warning, else of the signed values, to report not found
    string wrappedIdent(FileLine* refLocationp, VSymEnt* lookupSymp, const string& ident,
                        bool firstId) {
        const std::vector<string> identps = wrappedIdents(ident);
        for (const string& candidate : identps) {
            if (!(firstId ? findWithAltFallback(lookupSymp, candidate, "")
                          : findWithAltFlat(lookupSymp, candidate, ""))) {
                continue;
            }
            if (candidate != identps.front() && !forScopeCreation()
                && m_wrapWarned.emplace(refLocationp->ascii() + " " + candidate).second) {
                refLocationp->v3warn(NONSTD, "Signed index out of range of instance array: "
                                                 << AstNode::prettyNameQ(identps.front())
                                                 << "; selecting "
                                                 << AstNode::prettyNameQ(candidate)
                                                 << ", as the index taken as unsigned"
                                                 << " (IEEE 1800-2023 6.24.1, 23.6)");
            }
            return candidate;
        }
        return identps.front();
    }
    // The path findDotted last found, with the names of the elements of indexes of signed types
    // it selected (see V3LinkDot::wrapMarker)
    const string& dottedFound() const { return m_dottedFound; }
    VSymEnt* findDotted(FileLine* refLocationp, VSymEnt* lookupSymp, const string& dotname,
                        string& baddot, VSymEnt*& okSymp, bool firstId,
                        const AstCell** assertCtlBoundarypp = nullptr, bool* upwardp = nullptr,
                        bool exactIndices = false) {
        m_dottedFound.clear();
        // Given a dotted hierarchy name, return where in scope it is
        // Note when dotname=="" we just fall through and return lookupSymp
        // If upwardp is given, set true when found above the instance (IEEE 1800-2023 23.8)
        if (upwardp) *upwardp = false;
        UINFO(8, "    dottedFind se" << cvtToHex(lookupSymp) << " '" << dotname << "'");
        const VSymEnt* const fromSymp = lookupSymp;  // Scope of the reference
        const VSymEnt* firstSymp = nullptr;  // Found for the first identifier
        bool firstModName = false;  // First identifier found as a module name
        string leftname = dotname;
        okSymp = lookupSymp;  // So can list bad scopes
        bool connModport = false;  // In a modport only the instance connection names
        while (leftname != "") {  // foreach dotted part of xref name
            string::size_type pos = leftname.find('.');
            string ident;
            if (pos != string::npos) {
                ident = leftname.substr(0, pos);
                leftname = leftname.substr(pos + 1);
            } else {
                ident = leftname;
                leftname = "";
            }
            if (ident.find(V3LinkDot::wrapMarker()) != string::npos) {
                ident = wrappedIdent(refLocationp, lookupSymp, ident, firstId);
            }
            m_dottedFound = VString::dot(m_dottedFound, ".", ident);
            baddot = ident;  // So user can see where they botched it
            okSymp = lookupSymp;
            string altIdent;
            if (!forScopeCreation() && !exactIndices) {
                // GENFOR Begin is foo__BRA__##__KET__ after we've genloop unrolled,
                // but presently should be just "foo".
                // Likewise cell foo__[array] before we've expanded arrays is just foo.
                // Multi-dim iface arrays append multiple __BRA__..__KET__ suffixes; strip them
                // all.
                altIdent = ident;
                while (VString::endsWith(altIdent, "__KET__")) {
                    const auto braPos = altIdent.rfind("__BRA__");
                    if (braPos == string::npos) break;
                    altIdent = altIdent.substr(0, braPos);
                }
                if (altIdent == ident) altIdent.clear();
            }
            UINFO(8, "         id " << ident << " alt " << altIdent << " left " << leftname
                                    << " at se" << lookupSymp);
            // Spec says; Look at existing module (cellnames then modname),
            // then look up (inst name or modname)
            if (firstId) {
                // Check this module - subcellnames
                const AstCell* cellp = lookupSymp ? VN_CAST(lookupSymp->nodep(), Cell)
                                                  : nullptr;  // Replicated below
                // In a block flattened by V3Begin, its enclosing blocks are searched before the
                // module, which its symbol table falls back to (IEEE 1800-2023 23.8)
                VSymEnt* blockSymp = nullptr;
                for (VSymEnt* symp = lookupSymp; symp && VN_IS(symp->nodep(), CellInline);
                     symp = symp->parentp()) {
                    blockSymp = findWithAltFlat(symp, ident, altIdent);
                    // Only scopes, not variables, as in IEEE 1800-2023 23.8 a)
                    const AstVar* varp = blockSymp ? VN_CAST(blockSymp->nodep(), Var) : nullptr;
                    if (const AstVarScope* const vscp
                        = blockSymp ? VN_CAST(blockSymp->nodep(), VarScope) : nullptr) {
                        varp = vscp->varp();
                    }
                    if (varp && !varp->isIfaceRef()) blockSymp = nullptr;
                    if (blockSymp) break;
                }
                if (blockSymp) {
                    lookupSymp = blockSymp;
                } else if (VSymEnt* const findSymp
                           = findWithAltFallback(lookupSymp, ident, altIdent)) {
                    lookupSymp = findSymp;
                }

                // Check this module - cur modname
                else if (cellp && cellp->modp()->origName() == ident) {
                    firstModName = true;
                }
                // $root we walk up to Netlist
                else if (ident == "$root") {
                    lookupSymp = rootEntp();
                    // We've added the '$root' module, now everything else is one lower
                    if (forScopeCreation()) {
                        lookupSymp = lookupSymp->findIdFlat(ident);
                        UASSERT(lookupSymp, "Cannot find $root module under netlist");
                    }
                }
                // Move up and check cellname + modname
                else {
                    bool crossedCell = false;  // Crossed a cell boundary
                    const AstCell* fromCellp = nullptr;  // Instance first resolved outside of
                    bool leftCell = false;  // Left the instance, so an upwards reference
                    while (lookupSymp) {
                        if (!fromCellp) fromCellp = VN_CAST(lookupSymp->nodep(), Cell);
                        if (VN_IS(lookupSymp->nodep(), Cell)
                            || VN_IS(lookupSymp->nodep(), CellInline)) {
                            leftCell = true;
                        }
                        lookupSymp = lookupSymp->parentp();
                        cellp = lookupSymp ? VN_CAST(lookupSymp->nodep(), Cell)
                                           : nullptr;  // Replicated above
                        if (lookupSymp) {
                            UINFO(9, "    Up to " << lookupSymp);
                            if (cellp || VN_IS(lookupSymp->nodep(), CellInline)) {
                                crossedCell = true;
                            }
                            if (cellp && cellp->modp()->origName() == ident) {
                                firstModName = true;
                                break;
                            } else if (VSymEnt* const findSym2p
                                       = findWithAltFallback(lookupSymp, ident, altIdent)) {
                                lookupSymp = findSym2p;
                                if (crossedCell && VN_IS(lookupSymp->nodep(), Var)) {
                                    UINFO(9, "    Not found but matches var name in parent "
                                                 << lookupSymp);
                                    return nullptr;
                                }
                                break;
                            }
                        } else {
                            break;
                        }
                    }
                    if (!lookupSymp) return nullptr;  // Not found
                    if (fromCellp && !forScopeCreation() && !m_assertCtlLookup) {
                        markUpwardEscapes(fromCellp->modp(), ident, altIdent);
                    }
                    if (upwardp) *upwardp = leftCell;
                }
            } else {  // Searching for middle path component, must be a cell or interface port
                VSymEnt* findSymp = findWithAltFlat(lookupSymp, ident, altIdent);
                if (!findSymp && connModport)
                    findSymp = findConnModportScope(refLocationp, lookupSymp, ident);
                if (findSymp) {
                    lookupSymp = findSymp;
                } else {
                    // Try prefixed lookup for interface ports accessed through hierarchy
                    // (e.g., slave_inst.bus.data where bus is an interface port)
                    // After inlining, interface ports have prefixed names like
                    // top__DOT__slave_inst__DOT__bus
                    UINFO(8, "     middle-path: trying prefixed lookup for '" << ident << "'\n");
                    string baddot;
                    findSymp = findSymPrefixed(lookupSymp, ident, baddot, /*fallback=*/true,
                                               /*dotted=*/true);
                    UINFO(8, "     middle-path: prefixed lookup result: "
                                 << (findSymp ? "found" : "not found") << "\n");
                    if (findSymp) {
                        // Check if this is an interface reference variable
                        const AstVar* varp = VN_CAST(findSymp->nodep(), Var);
                        if (!varp) {
                            if (const AstVarScope* vscp = VN_CAST(findSymp->nodep(), VarScope)) {
                                varp = vscp->varp();
                            }
                        }
                        if (varp && varp->isIfaceRef()) {
                            // Found an interface port - use findSymp directly
                            // computeScopeAliases has already imported interface members
                            // into this symbol entry, so we use it instead of redirecting
                            // to the shared modport definition (which would cause all
                            // instances to resolve to the same symbols - bug #2656)
                            lookupSymp = findSymp;
                        } else {
                            // Non-interface symbol in middle path must be a cell (module instance)
                            // to continue hierarchical resolution
                            if (VN_IS(findSymp->nodep(), Cell)) {
                                lookupSymp = findSymp;
                            } else {
                                // Reject non-cell, non-interface symbols found via fallback
                                // to prevent accidental resolution to unrelated symbols
                                UINFO(8, "     middle-path: rejecting non-cell symbol\n");
                                return nullptr;
                            }
                        }
                    } else {
                        return nullptr;  // Not found
                    }
                }
            }
            if (lookupSymp) {
                if (const AstCell* const cellp = VN_CAST(lookupSymp->nodep(), Cell)) {
                    if (const AstNodeModule* const modp = cellp->modp()) {
                        if (assertCtlBoundarypp && v3Global.opt.hierarchical()
                            && modp->hierBlock()) {
                            *assertCtlBoundarypp = cellp;
                            return nullptr;
                        }
                        // Not when the scopes are made, where the blocks of this run are
                        // libraries, whose scopes hold their ports alone, and in a run not
                        // Verilating the blocks they are ordinary modules, whose contents the
                        // passes before the scopes report the references into. Not on a path
                        // from inside the block starting at its module's name either, which its
                        // own run resolves, as its top module.
                        if (modp->hierBlock() && !leftname.empty() && !forScopeCreation()
                            && !(!firstSymp && firstModName
                                 && hierBlockAbovep(fromSymp) == modp)) {
                            refLocationp->v3error("Cannot access scope inside hierarchical block");
                        } else if (VN_IS(modp, NotFoundModule)) {
                            refLocationp->v3error("Dotted reference to instance that refers to "
                                                  "missing module/interface: "
                                                  << modp->prettyNameQ());
                        }
                    }
                }
                if (!firstSymp) firstSymp = lookupSymp;
                const AstVar* const portVarp = VN_CAST(lookupSymp->nodep(), Var);
                const AstIfaceRefDType* const portRefp
                    = portVarp ? ifaceRefFromArray(portVarp->subDTypep()) : nullptr;
                connModport = portRefp && portRefp->connModport();
                // Follow scope alias for nested interface port access
                if (!leftname.empty()) {
                    auto aliasIt = m_scopeAliasMap[SAMN_IFTOP].find(lookupSymp);
                    if (aliasIt != m_scopeAliasMap[SAMN_IFTOP].end()) {
                        // Follow the chain, as the port may be connected to another port
                        do {
                            lookupSymp = aliasIt->second;
                            aliasIt = m_scopeAliasMap[SAMN_IFTOP].find(lookupSymp);
                        } while (aliasIt != m_scopeAliasMap[SAMN_IFTOP].end());
                    } else {
                        // No alias; try following IfaceRefDType to interface cell
                        const AstVar* varp = VN_CAST(lookupSymp->nodep(), Var);
                        if (!varp) {
                            if (const AstVarScope* const vscp
                                = VN_CAST(lookupSymp->nodep(), VarScope)) {
                                varp = vscp->varp();
                            }
                        }
                        if (varp && varp->isIfaceRef()) {
                            if (const AstIfaceRefDType* const ifaceRefp
                                = ifaceRefFromArray(varp->dtypep())) {
                                if (ifaceRefp->cellp() && existsNodeSym(ifaceRefp->cellp())) {
                                    lookupSymp = getNodeSym(ifaceRefp->cellp());
                                } else if (ifaceRefp->ifaceViaCellp()
                                           && existsNodeSym(ifaceRefp->ifaceViaCellp())) {
                                    lookupSymp = getNodeSym(ifaceRefp->ifaceViaCellp());
                                } else if (ifaceRefp->ifacep()
                                           && existsNodeSym(ifaceRefp->ifacep())) {
                                    lookupSymp = getNodeSym(ifaceRefp->ifacep());
                                }
                            }
                        }
                    }
                }
            }
            firstId = false;
        }
        return lookupSymp;
    }

    // A generate block or clocking block of the interface of modport symbol modportSymp, which
    // the modport does not list, reached as by other simulators through a port whose modport
    // only the instance connection names, else nullptr
    static VSymEnt* findConnModportScope(FileLine* refLocationp, VSymEnt* modportSymp,
                                         const string& ident) {
        if (!VN_IS(modportSymp->nodep(), Modport) || !modportSymp->fallbackp()) return nullptr;
        VSymEnt* const foundp = modportSymp->fallbackp()->findIdFlat(ident);
        if (!foundp || !(VN_IS(foundp->nodep(), GenBlock) || VN_IS(foundp->nodep(), Clocking))) {
            return nullptr;
        }
        refLocationp->v3warn(NONSTD, "Non-standard reference to "
                                         << AstNode::prettyNameQ(ident) << " through modport "
                                         << modportSymp->nodep()->prettyNameQ()
                                         << ", named by the instance connection, which does "
                                            "not list it");
        return foundp;
    }
    VSymEnt* findAssertCtlDotted(FileLine* flp, VSymEnt* scopep, const string& path,
                                 string& baddot, VSymEnt*& okSymp, bool firstId,
                                 const AstCell** boundarypp = nullptr) {
        // Once elaborated, a missing array element must not fall back to its scalar name.
        VL_RESTORER(m_assertCtlLookup);
        m_assertCtlLookup = true;
        return findDotted(flp, scopep, path, baddot, okSymp, firstId, boundarypp, nullptr,
                          forParamed());
    }

    static string removeLastInlineScope(const string& name) {
        string out = name;
        const string dot = "__DOT__";
        const size_t dotPos = out.rfind(dot, out.size() - dot.length() - 1);
        if (dotPos == string::npos) {
            return "";
        } else {
            return out.erase(dotPos + dot.length(), string::npos);
        }
    }

    // Find a simple name not found in the module of symp in the scopes above, the instantiating
    // one first, but not in other instances; the caller reports it if not a task or function
    // (IEEE 1800-2023 23.8). If passedModpsp is given, add the modules of the instances left.
    VSymEnt* findUpwardFTask(VSymEnt* symp, const string& name,
                             std::vector<AstNodeModule*>* passedModpsp = nullptr) {
        bool leftCell = false;
        string baddot;
        for (; symp; symp = symp->parentp()) {
            if (leftCell) {
                // A block flattened by V3Begin holds its names in its module, with its prefix
                const bool inlined = VN_IS(symp->nodep(), CellInline);
                if (VSymEnt* const foundp = findSymPrefixed(symp, name, baddot, inlined, false)) {
                    return foundp;
                }
            }
            if (const AstCell* const cellp = VN_CAST(symp->nodep(), Cell)) {
                leftCell = true;
                if (passedModpsp) passedModpsp->push_back(cellp->modp());
            } else if (VN_IS(symp->nodep(), CellInline)) {
                leftCell = true;
            }
        }
        return nullptr;
    }
    // When a simple name of modp found upwards resolves to different tasks from different
    // instances, mark the modules it resolves outside of, see markUpwardEscapes
    void markUpwardFTaskEscapes(AstNodeModule* modp, const string& name) {
        std::vector<AstNodeModule*> escapedModps;
        std::set<const AstNode*> targetps;
        for (VSymEnt* const instSymp : m_modInstSyms[modp]) {
            if (const VSymEnt* const foundp = findUpwardFTask(instSymp, name, &escapedModps)) {
                targetps.insert(foundp->nodep());
            }
        }
        if (targetps.size() < 2) return;
        for (AstNodeModule* const escModp : escapedModps) escModp->hasUpwardRef(true);
    }
    VSymEnt* findSymPrefixed(VSymEnt* lookupSymp, const string& dotname, string& baddot,
                             bool fallback, bool dotted) {
        // Find symbol in given point in hierarchy, allowing prefix (post-Inline)
        // For simplicity lookupSymp may be passed nullptr result from findDotted
        // If dotted, lookupSymp was named by the reference, so its shadowed blocks also apply
        if (!lookupSymp) return nullptr;
        UINFO(8, "    findSymPrefixed "
                     << dotname << " under se" << cvtToHex(lookupSymp)
                     << ((lookupSymp->symPrefix() == "") ? "" : " as ")
                     << ((lookupSymp->symPrefix() == "") ? "" : lookupSymp->symPrefix() + dotname)
                     << "  at se" << lookupSymp << " fallback=" << fallback);
        string prefix = lookupSymp->symPrefix();
        VSymEnt* foundp = nullptr;
        while (!foundp) {
            if (dotted) {
                foundp = lookupSymp->findIdFlatOrShadowed(prefix + dotname);  // Might be nullptr
            } else if (fallback) {
                foundp = lookupSymp->findIdFlat(prefix + dotname);
            } else {
                // A scoped name, which does not import a wildcard candidate
                foundp = lookupSymp->findIdFlatNoRef(prefix + dotname);
            }
            if (!foundp && fallback && lookupSymp->fallbackp()) {
                foundp = lookupSymp->fallbackp()->findIdFallback(prefix + dotname);
            }
            if (prefix.empty()) break;
            const string nextPrefix = removeLastInlineScope(prefix);
            if (prefix == nextPrefix) break;
            prefix = nextPrefix;
        }
        if (!foundp) baddot = dotname;
        return foundp;
    }
    static bool hasParamedBase(const AstClass* const classp) {
        std::set<const AstClass*> visited;
        // An interface class may extend several interface classes (IEEE 1800-2023 8.26)
        std::vector<const AstClass*> todo{classp};
        while (!todo.empty()) {
            const AstClass* const clsp = todo.back();
            todo.pop_back();
            if (!visited.insert(clsp).second) continue;
            for (const AstClassExtends* extendsp = clsp->extendsp(); extendsp;
                 extendsp = VN_AS(extendsp->nextp(), ClassExtends)) {
                if (extendsp->isImplements()) continue;
                const AstClass* const basep = extendsp->classOrNullp();
                // An unresolved or parameterized base may supply members after specialization.
                if (!basep || basep->hasGParam()) return true;
                todo.push_back(basep);
            }
        }
        return false;
    }
    // Whether a class 'classp' extends may declare a member 'name': the class template it extends,
    // or one that one extends, declares one (the names a template declares do not depend on its
    // parameters), or a class it extends is not known yet, e.g. a type parameter
    bool baseMayDeclare(const AstClass* classp, const string& name) {
        const auto pair = m_baseMayDeclare[classp].emplace(name, false);
        if (!pair.second) return pair.first->second;
        ++m_statBaseMayDeclare;
        bool may = false;
        for (const AstClassExtends* extendsp = classp->extendsp(); extendsp && !may;
             extendsp = VN_AS(extendsp->nextp(), ClassExtends)) {
            // Types are not inherited through 'implements' (IEEE 1800-2023 8.26.3)
            if (extendsp->isImplements()) continue;
            const AstNodeDType* const dtypep
                = extendsp->dtypep() ? extendsp->dtypep() : extendsp->childDTypep();
            const AstClassRefDType* const refp = VN_CAST(dtypep, ClassRefDType);
            may = !refp || getNodeSym(refp->classp())->findIdFlat(name)
                  || baseMayDeclare(refp->classp(), name);
        }
        m_baseMayDeclare[classp][name] = may;
        return may;
    }
    VDouble0 statBaseMayDeclare() const { return m_statBaseMayDeclare; }
    static bool checkIfClassOrPackage(const VSymEnt* const symp) {
        if (VN_IS(symp->nodep(), Class) || VN_IS(symp->nodep(), Package)) return true;

        // Helper: check if a RefDType might resolve to a class later.
        const auto isPotentialClassRef = [](const AstRefDType* refp) -> bool {
            return refp && !refp->typeofp()
                   && (!refp->classOrPackageOpp()
                       || VN_IS(refp->classOrPackageOpp(), ClassOrPackageRef));
        };

        // Helper: allow types that can represent a class/package handle or an unresolved ref.
        // BasicDType is allowed here only for null/object handles.
        const auto isValidTypeNode = [](const AstNode* nodep) -> bool {
            return VN_IS(nodep, VoidDType) || VN_IS(nodep, BasicDType)
                   || VN_IS(nodep, ClassRefDType) || VN_IS(nodep, ParseRef);
        };

        if (const AstTypedef* const typedefp = VN_CAST(symp->nodep(), Typedef)) {
            const AstNodeDType* dtypep = typedefp->subDTypep();
            if (!dtypep) dtypep = typedefp->childDTypep();
            if (VN_IS(dtypep, ClassRefDType)) return true;
            if (isPotentialClassRef(VN_CAST(dtypep, RefDType))) return true;
        } else if (const AstParamTypeDType* const paramTypep
                   = VN_CAST(symp->nodep(), ParamTypeDType)) {
            // Before V3Param the declared default is in childDTypep (possibly
            // wrapped in a RequireDType); after V3Param it is consumed and the
            // bound type is the resolved data type, e.g. a type parameter
            // inherited from a specialized base class (REQ #(Item) -> class Item).
            AstNode* childp = paramTypep->childDTypep();
            if (const AstRequireDType* const reqp = VN_CAST(childp, RequireDType)) {
                childp = reqp->lhsp();
            }
            const AstNode* const checkp = childp ? childp : paramTypep->skipRefp();
            if (isValidTypeNode(checkp) || isPotentialClassRef(VN_CAST(checkp, RefDType))) {
                return true;
            }
        }
        return false;
    }
    VSymEnt* resolveClassOrPackage(VSymEnt* lookSymp, AstClassOrPackageRef* nodep, bool fallback,
                                   bool classOnly, const string& forWhat,
                                   bool deferIfUnresolved = false,
                                   const std::set<AstClass*>* deferOuterClassesp = nullptr,
                                   bool* hidablep = nullptr, bool deferHidable = false) {
        if (nodep->classOrPackageSkipp()) return getNodeSym(nodep->classOrPackageSkipp());
        VSymEnt* foundp;
        const AstVar* varp = nullptr;
        VSymEnt* searchSymp = lookSymp;
        if (VL_UNCOVERABLE(searchSymp && VN_IS(searchSymp->nodep(), ParamTypeDType))) {
            searchSymp->nodep()->v3fatalSrc(  // LCOV_EXCL_LINE
                "resolveClassOrPackage: unexpected ParamTypeDType lookup");
        }
        if (fallback) {
            VSymEnt* currentLookSymp = searchSymp;
            do {
                foundp = currentLookSymp->findIdFlat(nodep->name());
                if (foundp && !checkIfClassOrPackage(foundp)) foundp = nullptr;
                if (!foundp && deferOuterClassesp) {
                    AstClass* const classp = VN_CAST(currentLookSymp->nodep(), Class);
                    // An inherited typedef may shadow a name in the next lexical scope, if a
                    // class it extends may declare one (else resolved now, as deferring it past
                    // V3Param leaves the class it may name unspecialized). With 'hidablep',
                    // resolve it now and flag it for checking once the base classes are
                    // specialized.
                    if (classp && nodep->name() != classp->name()
                        && deferOuterClassesp->count(classp)
                        && baseMayDeclare(classp, nodep->name())) {
                        if (!hidablep) return nullptr;
                        *hidablep = true;
                    }
                }
                if (!foundp) currentLookSymp = currentLookSymp->fallbackp();
            } while (!foundp && currentLookSymp);

            if (!foundp && !classOnly) {  // Look through package namespace
                foundp = packageEntp()->findIdFlat(nodep->name());
            }
        } else {
            foundp = searchSymp->findIdFlat(nodep->name());
            if (foundp && !checkIfClassOrPackage(foundp)) {
                varp = VN_CAST(foundp->nodep(), Var);
                foundp = nullptr;
            }
        }
        if (!foundp && v3Global.rootp()->stdPackagep()) {  // Look under implied std::
            foundp = getNodeSym(v3Global.rootp()->stdPackagep())->findIdFlat(nodep->name());
        }
        if (foundp) {
            nodep->classOrPackageNodep(foundp->nodep());
            return foundp;
        }
        if (varp) {
            const AstClass* const classp = VN_CAST(searchSymp->nodep(), Class);
            if (deferIfUnresolved && classp && hasParamedBase(classp)) return nullptr;
            nodep->v3error(varp->prettyNameQ()
                           << " is a variable and cannot be used as the scope before '::'"
                              " (IEEE 1800-2023 Annex A, class_scope)\n"
                           << nodep->warnMore() << "... Use a class type or a typedef for it");
            return nullptr;
        }
        // Resolved past a class whose bases may declare it, as without 'hidablep'
        if (deferIfUnresolved || (deferHidable && hidablep && *hidablep)) return nullptr;
        string suggest
            = suggestSymFallback(lookSymp, nodep->name(), LinkNodeMatcherClassOrPackage{});
        if (suggest.empty() && !classOnly) {
            suggest = suggestSymFlat(packageEntp(), nodep->name(), LinkNodeMatcherClassOrPackage{},
                                     true);
        }
        if (suggest.empty() && classOnly) {
            // If nothing was found, maybe there is a package with the same name as the class
            suggest = suggestPossiblyPackage(nodep->name());
        }
        nodep->v3error((classOnly ? "Class" : "Package/class")
                       << " for '" << forWhat  // extends/implements
                       << "' not found: " << nodep->prettyNameQ() << '\n'
                       << (suggest.empty() ? "" : nodep->warnMore() + suggest));
        return nullptr;
    }
    string suggestSymFallback(VSymEnt* lookupSymp, const string& name,
                              const VNodeMatcher& matcher) const {
        // Suggest alternative symbol in given point in hierarchy
        // Does not support inline, as we find user-level errors before inlining
        // For simplicity lookupSymp may be passed nullptr result from findDotted
        if (!lookupSymp) return "";
        VSpellCheck speller;
        lookupSymp->candidateIdFallback(&speller, &matcher);
        return speller.bestCandidateMsg(name);
    }
    string suggestSymFlat(VSymEnt* lookupSymp, const string& name, const VNodeMatcher& matcher,
                          bool includeType) const {
        if (!lookupSymp) return "";
        VSpellCheck speller;
        lookupSymp->candidateIdFlat(&speller, &matcher, includeType);
        return speller.bestCandidateMsg(name);
    }
    string suggestPossiblyPackage(const string& name) const {
        VSpellCheck speller;
        LinkNodeMatcherClassOrPackage matcher{};
        packageEntp()->candidateIdFlat(&speller, &matcher, true);
        for (const auto& candidate : speller.candidates()) {
            if (candidate.str == name) return "... Suggested alternative: "s + candidate.msg;
        }
        return "";
    }
};

LinkDotState* LinkDotState::s_errorThisp = nullptr;

//======================================================================
// Find the outermost named blocks in a statement

class LinkDotNamedBlocksVisitor final : public VNVisitorConst {
    std::vector<AstNodeBlock*> m_blockps;  // Found

    void visit(AstNodeBlock* nodep) override {
        if (nodep->unnamed()) {
            iterateChildrenConst(nodep);
        } else {
            m_blockps.push_back(nodep);
        }
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    explicit LinkDotNamedBlocksVisitor(AstNode* nodep) { iterateConst(nodep); }

public:
    static std::vector<AstNodeBlock*> find(AstNode* nodep) {
        return LinkDotNamedBlocksVisitor{nodep}.m_blockps;
    }
};

//======================================================================

class LinkDotFindVisitor final : public VNVisitor {
    // NODE STATE
    // Cleared on global
    //  *::user1p()             -> See LinkDotState
    //  *::user2p()             -> See LinkDotState
    //  AstIface::user3()       // bool. Interface stored in m_virtIfaces
    //  AstNodeDType::user3()   // bool. Searched by noteVirtIfacesVia()
    //  *::user4()              -> See LinkDotState
    const VNUser3InUse m_inuser3;

    // STATE
    LinkDotState* const m_statep;  // State to pass between visitors, including symbol table
    AstNodeModule* m_classOrPackagep = nullptr;  // Current package
    AstClocking* m_clockingp = nullptr;  // Current clocking block
    std::vector<AstScope*> m_scopes;  // Scopes detached during repeated module visits
    uint64_t m_statScopeVisits = 0;  // Non-top scopes encountered while finding instance symbols
    uint64_t m_statInstances = 0;  // Instances whose module is visited, for statistics
    VSymEnt* m_modSymp = nullptr;  // Symbol Entry for current module
    VSymEnt* m_curSymp = nullptr;  // Symbol Entry for current table, where to lookup/insert
    string
        m_hierParamsName;  // Name of module with hierarchical type parameters, empty when not used
    string m_scope;  // Scope text
    const AstNodeFTask* m_ftaskp = nullptr;  // Current function/task
    bool m_inRecursion = false;  // Inside a recursive module
    bool m_inPathBind = false;  // Inside an instance from a bind to an instance path
    // Values of AstNodeModule::user2 while processing the module
    static constexpr uint64_t PROCESSING = 1;
    static constexpr uint64_t PROCESSING_PATH_BOUND = 2;  // Within a path-bound instance
    int m_paramNum = 0;  // Parameter number, for position based connection
    bool m_explicitNew = false;  // Hit a "new" function
    int m_modBlockNum = 0;  // Begin block number in module, 0=none seen
    int m_modWithNum = 0;  // With block number, 0=none seen
    int m_modArgNum = 0;  // Arg block number for randomize(), 0=none seen
    const VSymEnt* m_genForVarSymp = nullptr;  // Genvar of generate loop, when under its block
    std::vector<AstIface*> m_virtIfaces;  // interfaces used as virtual,
                                          // needed for handleUnvisitedVirtIfaces()
    std::vector<const AstNode*> m_exportps;  // Exports in the current package, done at its end
    // Out-of-block interface method definitions in current module, as <port, task> names
    std::set<std::pair<std::string, std::string>> m_ifaceMethodDefs;
    // Errors on modules' interface ports for exported tasks/functions not defined, to report
    std::multimap<const AstNodeModule*, std::pair<const AstVar*, std::string>> m_missingExports;
    bool m_inGenerate = false;  // Under a generate if, case or loop, so maybe not elaborated

    // METHODS
    void doExports() {
        // Exports may precede the imports they name (IEEE 1800-2023 26.6), so are done once the
        // package is seen. An exported name must then be imported from the package named, so a
        // missing or local declaration is an error, even if declared after the export.
        for (const AstNode* const exportp : m_exportps) {
            const AstPackageExport* const nodep = VN_CAST(exportp, PackageExport);
            if (!nodep) {
                m_curSymp->exportStarStar();
                continue;
            }
            VSymEnt* const pkgSymp = m_statep->getNodeSym(nodep->packagep());
            m_curSymp->exportFromPackage(pkgSymp, nodep->name());
            if (!m_statep->forPrimary() || nodep->name() == "*") continue;
            const VSymEnt* const srcp = pkgSymp->findIdFlatNoRef(nodep->name());
            if (!srcp) continue;  // Already reported as not found
            const VSymEnt* const foundp = m_curSymp->findIdFlat(nodep->name());
            if (foundp && foundp->nodep() == srcp->nodep() && foundp->exported()) continue;
            const string nameQ
                = "'" + nodep->packagep()->prettyName() + "::" + nodep->prettyName() + "'";
            if (!foundp || foundp->imported()) {
                nodep->v3error("Export object not imported: " << nameQ
                                                              << " (IEEE 1800-2023 26.6)");
            } else {
                nodep->v3error("Export object conflicts with local declaration: "
                               << nameQ << " (IEEE 1800-2023 26.6)\n"
                               << nodep->warnContextPrimary() << '\n'
                               << foundp->nodep()->warnOther()
                               << "... Location of local declaration\n"
                               << foundp->nodep()->warnContextSecondary());
            }
        }
        m_exportps.clear();
    }
    void makeImplicitNew(AstClass* nodep) {
        AstFunc* const newp = new AstFunc{nodep->fileline(), "new"};
        // If needed, super.new() call is added the 2nd pass of V3LinkDotResolve,
        // because base classes are already resolved there.
        newp->isConstructor(true);
        nodep->addMembersp(newp);
        UINFO(8, "Made implicit new for " << nodep->name() << ": " << nodep);
        m_statep->insertBlock(m_curSymp, newp->name(), newp, m_classOrPackagep);
    }

    static bool isHierBlockWrapper(const string& name) {
        const V3HierBlockOptSet& hierBlocks = v3Global.opt.hierBlocks();
        return hierBlocks.find(name) != hierBlocks.end();
    }

    void moveExternFuncDecl(AstNodeFTask* nodep, AstClass* classp) {
        // Move an 'extern function|task' to inside a class or, from an outer to inner-class
        if (nodep->isExternDef()) return;
        // Move it to proper spot under the target class
        nodep->unlinkFrBack();
        classp->addMembersp(nodep);
        nodep->isExternDef(true);  // So we check there's a matching extern
        nodep->classOrPackagep()->unlinkFrBack()->deleteTree();
        // Any "Type::" reference in the function's IO, its return variable included, are really
        // "MovedToClass::" references. A default argument value may be given only in the
        // prototype (IEEE 1800-2023 8.24)
        VSymEnt* const protoSymp
            = m_statep->getNodeSym(classp)->findIdFlat("extern " + nodep->name());
        for (AstNode* const declp : nodep->declspList()) {
            AstVar* const portp = VN_CAST(declp, Var);
            if (!portp || !portp->isIO()) continue;
            moveExternFuncDeclRefs(portp, classp);
            const VSymEnt* const protoPortSymp
                = protoSymp ? protoSymp->findIdFlat(portp->name()) : nullptr;
            const AstVar* const protoPortp
                = protoPortSymp ? VN_CAST(protoPortSymp->nodep(), Var) : nullptr;
            if (protoPortp && protoPortp->valuep() && !portp->valuep()) {
                portp->valuep(protoPortp->valuep()->cloneTree(false));
            }
        }
    }
    void moveExternFuncDeclRefs(AstNode* nodep, AstClass* classp) {
        nodep->foreach([this, classp](AstClassOrPackageRef* refp) {  //
            if (refp->name() == classp->name() && !refp->paramsp()) {
                UINFO(9, "Cleaning up external function type for class " << refp);
                AstDot* const dotp = VN_CAST(refp->backp(), Dot);
                if (dotp && dotp->lhsp() == refp) {
                    // If had DOT(CLASSREF this, ...) the DOT can go away
                    dotp->replaceWith(dotp->rhsp()->unlinkFrBack());
                    VL_DO_DANGLING2(pushDeletep(dotp), dotp, refp);
                } else {
                    VL_DO_DANGLING(pushDeletep(refp->unlinkFrBack()), refp);
                }
            }
        });
    }
    // Resolve an out-of-block declaration's class scope to its class or package
    AstNodeModule* resolveExternScope(VSymEnt* lookSymp, AstNode* scopep, bool fallback) {
        // The scope may be '::'-chained, e.g. 'pkg::outer::inner' (IEEE 1800-2023 8.24);
        // each later name is looked up inside the previous one
        if (AstDot* const dotp = VN_CAST(scopep, Dot)) {
            AstNodeModule* const lhsp = resolveExternScope(lookSymp, dotp->lhsp(), fallback);
            if (!lhsp) return nullptr;
            return resolveExternScope(m_statep->getNodeSym(lhsp), dotp->rhsp(), false);
        }
        AstClassOrPackageRef* const refp = VN_AS(scopep, ClassOrPackageRef);
        iterate(refp);  // Links '$unit'
        m_statep->resolveClassOrPackage(lookSymp, refp, fallback, false,
                                        "External definition :: reference");
        return refp->classOrPackageSkipp();
    }

    // VISITORS
    void visit(AstNetlist* nodep) override {  // FindVisitor::
        // Process $unit or other packages
        // Not needed - dotted references not allowed from inside packages
        // for (AstNodeModule* nodep = v3Global.rootp()->modulesp();
        //     nodep; nodep=VN_AS(nodep->nextp(), NodeModule)) {
        //    if (VN_IS(nodep, Package)) {}}

        m_statep->insertDUnit(nodep);

        // First back iterate, to find all packages. Backward as must do base
        // packages before using packages
        iterateChildrenBackwardsConst(nodep);

        // The first modules in the list are always the top modules
        // (sorted before this is called).
        // This may not be the module with isTop() set, as early in the steps,
        // wrapTop may have not been created yet.
        // $unit and the constant pool always exist, so nothing else, and nothing in $unit,
        // means nothing was given
        AstNodeModule* const modulesp = nodep->modulesp();
        UASSERT_OBJ(modulesp, nodep, "$unit should always be in the netlist");
        if (m_statep->forPrimary()) {
            const bool onlyBuiltins = [&]() {
                for (AstNodeModule* modp = modulesp; modp;
                     modp = VN_AS(modp->nextp(), NodeModule)) {
                    if (!modp->isDollarUnit() && !modp->isConstPool()) return false;
                }
                return true;
            }();
            if (onlyBuiltins && !v3Global.rootp()->dollarUnitPkgp()->stmtsp()) {
                nodep->v3error("No top level module found");
            }
        }
        for (AstNodeModule* modp = nodep->modulesp(); modp && modp->isTop();
             modp = VN_AS(modp->nextp(), NodeModule)) {
            UINFO(8, "Top Module: " << modp);
            m_scope = "TOP";

            if (!m_statep->forScopeCreation() && v3Global.opt.topIfacesSupported()) {
                for (AstNode* const subnodep : modp->stmtspList()) {
                    if (AstVar* const varp = VN_CAST(subnodep, Var)) {
                        if (varp->isIfaceRef()) {
                            const AstNodeDType* const subtypep = varp->subDTypep();
                            const AstIfaceRefDType* ifacerefp = nullptr;
                            if (VN_IS(subtypep, IfaceRefDType)) {
                                ifacerefp = VN_AS(varp->subDTypep(), IfaceRefDType);
                            } else if (VN_IS(subtypep, BracketArrayDType)) {
                                const AstBracketArrayDType* const arrp
                                    = VN_AS(subtypep, BracketArrayDType);
                                const AstNodeDType* const arrsubtypep = arrp->subDTypep();
                                if (VN_IS(arrsubtypep, IfaceRefDType)) {
                                    ifacerefp = VN_AS(arrsubtypep, IfaceRefDType);
                                }
                            } else if (VN_IS(subtypep, UnpackArrayDType)) {
                                const AstUnpackArrayDType* const arrp
                                    = VN_AS(subtypep, UnpackArrayDType);
                                const AstNodeDType* const arrsubtypep = arrp->subDTypep();
                                if (VN_IS(arrsubtypep, IfaceRefDType)) {
                                    ifacerefp = VN_AS(arrsubtypep, IfaceRefDType);
                                }
                            }

                            if (ifacerefp && !ifacerefp->cellp()) {
                                // A dummy cell to keep the top level interface alive and correctly
                                // optimized for default parameter values
                                AstCell* ifacecellp
                                    = new AstCell{nodep->fileline(),
                                                  nodep->fileline(),
                                                  modp->name() + "__02E" + varp->name(),
                                                  ifacerefp->ifaceName(),
                                                  nullptr,
                                                  nullptr,
                                                  nullptr};
                                ifacecellp->modp(ifacerefp->ifacep());
                                ifacecellp->assertCtlIfaceOriginp(varp);
                                m_curSymp = m_modSymp
                                    = m_statep->insertTopIface(ifacecellp, m_scope);
                                iterate(ifacecellp);
                                m_statep->keepTopIfaceCell(ifacecellp);
                            }
                        }
                    }
                }
            }

            m_curSymp = m_modSymp = m_statep->insertTopCell(modp, m_scope);
            { iterate(modp); }

            m_scope = "";
            m_curSymp = m_modSymp = nullptr;
        }
    }
    // Note the interface a virtual interface type names, see handleUnvisitedVirtIfaces()
    void noteVirtIface(const AstIfaceRefDType* nodep) {
        if (!m_statep->forScopeCreation() && nodep->isVirtual() && nodep->ifacep()
            && !nodep->ifacep()->user3() && !m_statep->keptTemplate(nodep->ifacep())) {
            m_virtIfaces.push_back(nodep->ifacep());
            m_statep->addVirtIface(nodep->ifacep());
            nodep->ifacep()->user3(true);
        }
    }
    // Note the virtual interfaces data type 'dtypep' and the types it refers to name, as V3Param
    // moves the types it widths to the type table, which this visitor skips
    void noteVirtIfacesVia(AstNodeDType* dtypep) {
        while (dtypep && !dtypep->user3SetOnce()) {
            if (const AstIfaceRefDType* const irefp = VN_CAST(dtypep, IfaceRefDType)) {
                noteVirtIface(irefp);
                return;
            }
            if (const AstNodeUOrStructDType* const sdtypep = VN_CAST(dtypep, NodeUOrStructDType)) {
                for (AstMemberDType* const memberp : sdtypep->memberspList()) {
                    noteVirtIfacesVia(memberp->subDTypep());
                }
                return;
            }
            dtypep = dtypep->subDTypep();
        }
    }
    void visit(AstTypeTable*) override {}  // FindVisitor::
    void visit(AstIfaceRefDType* nodep) override {  // FindVisitor::
        noteVirtIface(nodep);
        iterateChildren(nodep);
    }
    void visit(AstNodeDType* nodep) override {  // FindVisitor::
        iterateChildren(nodep);
        noteVirtIfacesVia(nodep->subDTypep());
    }
    void visit(AstNodeModule* nodep) override {  // FindVisitor::
        // Called on top module from Netlist, other modules from the cell creating them,
        // and packages
        UINFO(8, "   " << nodep);
        // m_curSymp/m_modSymp maybe nullptr for packages and non-top modules
        // Packages will be under top after the initial phases, but until then
        // need separate handling
        const bool standalonePkg
            = !m_modSymp && !m_statep->forScopeCreation() && VN_IS(nodep, Package);
        const bool doit = (m_modSymp || standalonePkg);
        VL_RESTORER_COPY(m_scope);
        VL_RESTORER(m_classOrPackagep);
        VL_RESTORER(m_modSymp);
        VL_RESTORER(m_curSymp);
        VL_RESTORER(m_paramNum);
        VL_RESTORER(m_modBlockNum);
        VL_RESTORER(m_modWithNum);
        VL_RESTORER(m_modArgNum);
        // A module within an instance bound to an instance path may instantiate a module it
        // is bound into, as within it the bound instances are skipped (see visit(AstCell))
        const uint64_t processing = m_inPathBind ? PROCESSING_PATH_BOUND : PROCESSING;
        if (doit && nodep->user2() == processing) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Identically recursive module (module instantiates "
                          "itself, without changing parameters): "
                              << AstNode::prettyNameQ(nodep->origName()));
        } else if (doit) {
            UINFO(4, "     Link Module: " << nodep);
            UASSERT_OBJ(!nodep->dead(), nodep, "Module in instance tree mislabeled as dead?");
            AstPackage* const pkgp = VN_CAST(nodep, Package);
            m_classOrPackagep = pkgp;
            if (standalonePkg) {
                if (pkgp->isDollarUnit()) {
                    m_curSymp = m_modSymp = m_statep->dunitEntp();
                    nodep->user1p(m_curSymp);
                } else {
                    VSymEnt* const upperSymp = m_statep->packageEntp();
                    m_scope = nodep->name();
                    m_curSymp = m_modSymp = m_statep->insertBlock(upperSymp, nodep->origName(),
                                                                  nodep, m_classOrPackagep);
                    UINFO(9, "New module scope " << m_curSymp);
                }
            }
            //
            m_paramNum = 0;
            m_modBlockNum = 0;
            m_modWithNum = 0;
            m_modArgNum = 0;
            // m_modSymp/m_curSymp for non-packages set by AstCell above this module
            // Iterate
            VL_RESTORER_CLEAR(m_ifaceMethodDefs);
            const uint64_t wasProcessing = nodep->user2();
            nodep->user2(processing);
            iterateChildren(nodep);
            if (pkgp) doExports();
            nodep->user2(wasProcessing);
            if (m_statep->forPrimary()) {
                // Out-of-block definitions are moved on the first visit, so check only then
                if (!nodep->user4()) checkModportExports(nodep);
                if (!m_inGenerate) reportMissingExports(nodep);
            }
            nodep->user4(true);
            // Interfaces need another pass when signals are resolved. When creating
            // scopes this is done from the AstScopes in LinkDotScopeVisitor instead, as
            // only those entries hold the AstVarScopes the modport items resolve against.
            if (!m_statep->forScopeCreation()) {
                if (AstIface* const ifacep = VN_CAST(nodep, Iface)) {
                    m_statep->insertIfaceModSym(ifacep, m_curSymp);
                }
            }
        } else if (!nodep->dead() && isHierBlockWrapper(nodep->name())) {
            UINFO(5, "Module is hierarchical block, must not be dead: " << nodep);
            m_scope = nodep->name();
            VSymEnt* const upperSymp = m_curSymp ? m_curSymp : m_statep->rootEntp();
            m_curSymp = m_modSymp
                = m_statep->insertBlock(upperSymp, nodep->name() + "::", nodep, m_classOrPackagep);
            iterateChildren(nodep);
            nodep->user4(true);
        } else {  // !doit
            if (nodep->hierParams()) {
                UINFO(1, "Found module with hier type parameters");
                m_hierParamsName = nodep->name();
                for (const AstNode* const stmtp : nodep->stmtspList()) {
                    if (const AstTypedef* const tdefp = VN_CAST(stmtp, Typedef)) {
                        UINFO(1, "Inserting hier type parameter typedef: " << tdefp);
                        VSymEnt* const upperSymp = m_curSymp ? m_curSymp : m_statep->rootEntp();
                        m_curSymp = m_modSymp = m_statep->insertBlock(upperSymp, nodep->name(),
                                                                      nodep, m_classOrPackagep);
                    }
                }
            } else {
                // Will be optimized away later
                // Can't remove now, as our backwards iterator will throw up
                UINFO(5, "Module not under any CELL or top - dead module: " << nodep);
            }
        }
    }

    void visit(AstClass* nodep) override {  // FindVisitor::
        UASSERT_OBJ(m_curSymp, nodep, "Class not under module/package/$unit");
        UINFO(8, "   " << nodep);
        VL_RESTORER_COPY(m_scope);
        VL_RESTORER(m_classOrPackagep);
        VL_RESTORER(m_modSymp);
        VL_RESTORER(m_curSymp);
        VL_RESTORER(m_paramNum);
        VL_RESTORER(m_modBlockNum);
        VL_RESTORER(m_modWithNum);
        VL_RESTORER(m_modArgNum);
        VL_RESTORER(m_explicitNew);
        {
            UINFO(4, "     Link Class: " << nodep);
            VSymEnt* const upperSymp = m_curSymp;
            m_scope = m_scope + "." + nodep->name();
            m_classOrPackagep = nodep;
            // A template V3Param kept after an error must not hide its default clone.
            m_curSymp = m_modSymp = m_statep->insertBlock(
                upperSymp, nodep->dead() ? "" : nodep->name(), nodep, m_classOrPackagep);
            // A class's names resolve from where it is declared (IEEE 1800-2023 8.23, 23.8), so
            // from each instance of its declaring scope. V3Param copies a module per instance
            // for a class naming a scope (see instanceStateRefp), and V3Scope reports a class
            // used by several instances otherwise.
            m_statep->insertInstanceSym(nodep, m_curSymp);
            m_statep->insertMap(m_curSymp, m_scope);
            UINFO(9, "New module scope " << m_curSymp);
            //
            m_paramNum = 0;
            m_modBlockNum = 0;
            m_modWithNum = 0;
            m_modArgNum = 0;
            m_explicitNew = false;
            // m_modSymp/m_curSymp for non-packages set by AstCell above this module
            // Iterate
            iterateChildren(nodep);
            nodep->user4(true);
            // Implicit new needed?
            if (!m_explicitNew && m_statep->forPrimary()) makeImplicitNew(nodep);
        }
    }
    void visit(AstClassOrPackageRef* nodep) override {  // FindVisitor::
        if (!nodep->classOrPackageNodep() && nodep->name() == "$unit") {
            nodep->classOrPackageNodep(v3Global.rootp()->dollarUnitPkgp());
        }
        iterateChildren(nodep);
    }
    void visit(AstScope* nodep) override {  // FindVisitor::
        UASSERT_OBJ(m_statep->forScopeCreation(), nodep,
                    "Scopes should only exist right after V3Scope");
        // Detach on first encounter, will re add at the end.
        // Otherwise would be visited O(cells^2) time after V3Scope
        if (!nodep->isTop()) {
            ++m_statScopeVisits;
            nodep->unlinkFrBack();
            m_scopes.push_back(nodep);
        }
    }
    // Return if the instance, from a bind to an instance path, is in the instance it names
    bool isBindTarget(const AstCell* nodep) const {
        const VSymEnt* symp = m_curSymp;
        const std::deque<string> names = VString::split(nodep->bindPath(), '.');
        for (auto it = names.crbegin(); it != names.crend(); ++it, symp = symp->parentp()) {
            if (symp->nodep()->name() != *it) return false;
        }
        const AstCell* const cellp = VN_CAST(symp->nodep(), Cell);
        const AstNodeModule* const modp
            = cellp ? cellp->modp() : VN_CAST(symp->nodep(), NodeModule);
        return modp && modp->origName() == nodep->bindModName();
    }
    void visit(AstCell* nodep) override {  // FindVisitor::
        UINFO(5, "   CELL under " << m_scope << " is " << nodep);
        // Process XREFs/etc inside pins
        if (nodep->recursive() && m_inRecursion) {
            // Do not expand again, resolve the name to the existing expansion of the clone
            m_curSymp->reinsert(nodep->origName(), m_statep->getNodeSym(nodep->modp()));
            return;
        }
        // An instance from a bind to an instance path is only in the instances on the path,
        // which, as generate loops are not unrolled yet, are all their iterations
        if (nodep->pathBind() && m_statep->forPrimary() && !isBindTarget(nodep)) return;
        iterateChildren(nodep);
        // Recurse in, preserving state
        VL_RESTORER_COPY(m_scope);
        VL_RESTORER(m_modSymp);
        VL_RESTORER(m_curSymp);
        VL_RESTORER(m_paramNum);
        VL_RESTORER(m_inRecursion);
        VL_RESTORER(m_inPathBind);
        // Where do we add it?
        VSymEnt* aboveSymp = m_curSymp;
        const string origname = AstNode::dedotName(nodep->name());
        string::size_type pos = origname.rfind('.');
        if (pos != string::npos) {
            // Flattened, find what CellInline it should live under
            const string scope = origname.substr(0, pos);
            string baddot;
            VSymEnt* okSymp;
            aboveSymp
                = m_statep->findDotted(nodep->fileline(), aboveSymp, scope, baddot, okSymp, false);
            UASSERT_OBJ(aboveSymp, nodep,
                        "Can't find instance insertion point at "
                            << AstNode::prettyNameQ(baddot) << " in: " << nodep->prettyNameQ());
        }
        {
            m_scope = m_scope + "." + nodep->name();
            m_curSymp = m_modSymp = m_statep->insertCell(aboveSymp, m_modSymp, nodep, m_scope);
            if (m_statep->forPrimary()) m_statep->cellInstSym(nodep, m_curSymp);
            m_inRecursion = nodep->recursive();
            m_inPathBind = m_inPathBind || nodep->pathBind();
            // We don't report NotFoundModule, as may be a unused module in a generate
            if (nodep->modp()) {
                ++m_statInstances;
                iterate(nodep->modp());
            }
        }
    }
    void visit(AstCellInline* nodep) override {  // FindVisitor::
        UINFO(5, "   CELLINLINE under " << m_scope << " is " << nodep);
        VSymEnt* aboveSymp = m_curSymp;
        std::string ident = nodep->name();
        // If baz__DOT__foo__DOT__bar, we need to find baz__DOT__foo and add bar to it.
        const std::string::size_type pos = ident.rfind("__DOT__");
        if (pos != std::string::npos) {
            const std::string dotted = ident.substr(0, pos);
            ident = ident.substr(pos + std::strlen("__DOT__"));
            std::string baddot;
            VSymEnt* okSymp;
            aboveSymp = m_statep->findDotted(nodep->fileline(), aboveSymp, dotted, baddot, okSymp,
                                             false);
            UASSERT_OBJ(aboveSymp, nodep,
                        "Can't find cellinline insertion point at "
                            << AstNode::prettyNameQ(baddot) << " in: " << nodep->prettyNameQ());
        }
        m_statep->insertInline(aboveSymp, m_modSymp, nodep, ident);
    }
    void visit(AstDefParam* nodep) override {  // FindVisitor::
        nodep->user1p(m_curSymp);
        if (nodep->checkTarget()) m_statep->defParamScope(nodep, m_curSymp);
        if (m_statep->forPrimary()) m_statep->defParamInstScope(nodep, m_curSymp);
        iterateChildren(nodep);
    }
    void visit(AstRefDType* nodep) override {  // FindVisitor::
        nodep->user1p(m_curSymp);
        iterateChildren(nodep);
    }
    void visit(AstNodeGen* nodep) override {  // FindVisitor::
        // Generate if, case and loop; a generate block has its own visit
        VL_RESTORER(m_inGenerate);
        m_inGenerate = true;
        iterateChildren(nodep);
    }
    void visit(AstGenBlock* nodep) override {  // FindVisitor::
        UINFO(5, "   " << nodep);
        if (nodep->name() == "" && nodep->unnamedScope()) {
            // Unnamed blocks are only important when they contain var
            // decls, so search for them. (Otherwise adding all the
            // unnamed#'s would just confuse tracing variables in
            // places such as tasks, where "task ...; begin ... end"
            // are common.
            std::string name;
            const std::string stepStr
                = m_statep->forPrimary() ? "" : std::to_string(m_statep->stepNumber()) + "_";
            do {
                ++m_modBlockNum;
                name = "unnamedblk" + stepStr + cvtToStr(m_modBlockNum);
                // Increment again if earlier pass of V3LinkDot claimed this name
            } while (m_curSymp->findIdFlat(name));
            nodep->name(name);
        }
        if (nodep->name() == "") {
            iterateChildren(nodep);
        } else {
            VL_RESTORER(m_curSymp);
            {
                m_curSymp
                    = m_statep->insertBlock(m_curSymp, nodep->name(), nodep, m_classOrPackagep);
                m_curSymp->fallbackp(VL_RESTORER_PREV(m_curSymp));
                // Iterate
                if (AstGenFor* const forp = nodep->genforp()) {
                    // The loop generate scheme, and a genvar it declares, are outside the scope
                    // of the generate block, where the implicit localparam hides the genvar
                    // (IEEE 1800-2023 27.4)
                    // The loop body may not be elaborated, as under visit(AstNodeGen*)
                    VL_RESTORER(m_inGenerate);
                    m_inGenerate = true;
                    VSymEnt* const blockSymp = m_curSymp;
                    m_curSymp = new VSymEnt{m_statep->symsp(), forp};
                    m_curSymp->parentp(VL_RESTORER_PREV(m_curSymp));
                    m_curSymp->fallbackp(VL_RESTORER_PREV(m_curSymp));
                    forp->user1p(m_curSymp);
                    iterateAndNextNull(nodep->itemsp());
                    iterateAndNextNull(forp->initsp());
                    iterateAndNextNull(forp->condp());
                    iterateAndNextNull(forp->incsp());
                    VL_RESTORER(m_genForVarSymp);
                    m_genForVarSymp
                        = m_curSymp->findIdFallback(VN_AS(forp->initsp(), Assign)->lhsp()->name());
                    m_curSymp = blockSymp;
                    iterateAndNextNull(forp->itemsp());
                } else {
                    iterateChildren(nodep);
                }
            }
        }
    }
    void visit(AstNodeBlock* nodep) override {  // FindVisitor::
        UINFO(5, "   " << nodep);
        if (nodep->name() == "" && nodep->unnamed()) {
            // Unnamed blocks are only important when they contain var
            // decls, so search for them. (Otherwise adding all the
            // unnamed#'s would just confuse tracing variables in
            // places such as tasks, where "task ...; begin ... end"
            // are common.
            const auto containsDecl = [](const AstNode* nodesp) -> bool {
                for (const AstNode* np = nodesp; np; np = np->nextp()) {
                    if (VN_IS(np, Var) || VN_IS(np, Foreach)) return true;
                }
                return false;
            };
            const bool needName = nodep->declsp() || containsDecl(nodep->stmtsp());
            if (needName) {
                const std::string stepStr
                    = m_statep->forPrimary() ? "" : std::to_string(m_statep->stepNumber()) + "_";
                std::string name;
                do {
                    ++m_modBlockNum;
                    name = "unnamedblk" + stepStr + cvtToStr(m_modBlockNum);
                    // Increment again if earlier pass of V3LinkDot claimed this name
                } while (m_curSymp->findIdFlat(name));
                nodep->name(name);
            }
        }
        if (nodep->name() == "") {
            iterateChildren(nodep);
        } else {
            VL_RESTORER(m_curSymp);
            {
                m_curSymp
                    = m_statep->insertBlock(m_curSymp, nodep->name(), nodep, m_classOrPackagep);
                m_curSymp->fallbackp(VL_RESTORER_PREV(m_curSymp));
                // Iterate
                iterateChildren(nodep);
            }
        }
    }
    // Check the module defines the tasks/functions exported by its interface ports' modports
    void checkModportExports(const AstNodeModule* nodep) {
        // IEEE 1800-2023 25.7: Only for ports declared with an interface and modport. Not for a
        // port used in a connection to an instance, as a module below may define the
        // task/function.
        for (const AstNode* stmtp = nodep->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            const AstVar* const varp = VN_CAST(stmtp, Var);
            if (!varp || !varp->isIfaceRef()) continue;
            const AstIfaceRefDType* const refp = VN_CAST(varp->childDTypep(), IfaceRefDType);
            // An interface that was not found is already reported
            if (!refp || !refp->ifacep() || refp->modportName().empty()) continue;
            if (nodep->exists([&](const AstPin* pinp) {
                    return pinp->exists(
                        [&](const AstParseRef* prefp) { return prefp->name() == varp->name(); });
                })) {
                continue;
            }
            for (const AstNode* itemp = refp->ifacep()->stmtsp(); itemp; itemp = itemp->nextp()) {
                const AstModport* const modportp = VN_CAST(itemp, Modport);
                if (!modportp || modportp->name() != refp->modportName()) continue;
                for (const AstNode* mpItemp = modportp->varsp(); mpItemp;
                     mpItemp = mpItemp->nextp()) {
                    const AstModportFTaskRef* const ftaskRefp = VN_CAST(mpItemp, ModportFTaskRef);
                    if (ftaskRefp && ftaskRefp->isExport()
                        && !m_ifaceMethodDefs.count({varp->name(), ftaskRefp->name()})) {
                        m_missingExports.emplace(
                            nodep, std::make_pair(varp, "Module connected to modport "
                                                            + modportp->prettyNameQ()
                                                            + " does not define exported "
                                                              "task/function "
                                                            + ftaskRefp->prettyNameQ()
                                                            + " (IEEE 1800-2023 25.7)"));
                    }
                }
            }
        }
    }
    // Report the errors found by checkModportExports for a module
    void reportMissingExports(const AstNodeModule* nodep) {
        // Only once the module is instantiated outside generate constructs, as an elaboration
        // error, but before elaboration
        const auto range = m_missingExports.equal_range(nodep);
        for (auto it = range.first; it != range.second; ++it) {
            it->second.first->v3error(it->second.second);
        }
        m_missingExports.erase(range.first, range.second);
    }
    // Handle out-of-block interface method definition (IEEE 1800-2023 25.7)
    // Move task body from module into the interface's prototype task,
    // rewriting port-prefixed references in the body.
    void moveIfaceExportBody(AstNodeFTask* nodep) {
        const string& portName = nodep->ifacePortName();
        UINFO(5, "   moveIfaceExportBody: port=" << portName << " task=" << nodep->name());
        // Look up the interface port variable in the module's symbol table
        VSymEnt* const portSymp = m_modSymp->findIdFallback(portName);
        if (!portSymp) {
            nodep->v3error("Interface port not found for out-of-block definition: '"
                           << portName << "' (IEEE 1800-2023 25.7)");
            nodep->unlinkFrBack();
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        AstVar* const portp = VN_CAST(portSymp->nodep(), Var);
        if (!portp) {
            nodep->v3fatalSrc("Out-of-block definition port is not a variable: " << portName);
            return;
        }
        // Get the interface name from the port's type
        // At this stage dtypep() may not be set yet; check childDTypep() too
        AstIfaceRefDType* ifaceRefDtp = nullptr;
        if (portp->dtypep()) { ifaceRefDtp = VN_CAST(portp->dtypep(), IfaceRefDType); }
        if (!ifaceRefDtp && portp->childDTypep()) {
            ifaceRefDtp = VN_CAST(portp->childDTypep(), IfaceRefDType);
        }
        if (!ifaceRefDtp) {
            nodep->v3error("Out-of-block definition port is not an interface port: '"
                           << portName << "' (IEEE 1800-2023 25.7)");
            nodep->unlinkFrBack();
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        const string ifaceName = ifaceRefDtp->ifaceName();
        UINFO(5, "   moveIfaceExportBody: iface=" << ifaceName);
        // Find the interface module by name
        AstNodeModule* const ifaceModp = m_statep->findModuleSym(ifaceName);
        if (!ifaceModp) {
            nodep->v3fatalSrc("Interface not found for out-of-block definition: " << ifaceName);
            return;
        }
        // Find the prototype task in the interface
        AstNodeFTask* protoTaskp = nullptr;
        for (AstNode* const itemp : ifaceModp->stmtspList()) {
            if (AstNodeFTask* const ftaskp = VN_CAST(itemp, NodeFTask)) {
                if (ftaskp->name() == nodep->name() && ftaskp->prototype()) {
                    protoTaskp = ftaskp;
                    break;
                }
            }
        }
        if (!protoTaskp) {
            nodep->v3error("No matching export prototype found in interface "
                           << ifaceName << " for task " << nodep->prettyNameQ()
                           << " (IEEE 1800-2023 25.7)");
            nodep->unlinkFrBack();
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        // Move non-port declarations and statements from the out-of-block task
        // to the prototype task. Rewrite port.X references to just X in the body, but for an
        // expression port X of the port's modport, if it exports the task, which names its
        // expression through the modport (IEEE 1800-2023 25.5.4).
        // They go in a block named for the task, as their unnamed blocks are numbered
        // in this module, so would clash with the interface's own.
        AstBegin* const bodyp
            = new AstBegin{nodep->fileline(), "__Vexport_" + nodep->name(), nullptr, true};
        std::unordered_set<std::string> exprPortNames;
        if (AstModport* const modportp
            = exportingModport(ifaceModp, ifaceRefDtp->modportName(), nodep->name())) {
            for (const AstNode* itemp = modportp->varsp(); itemp; itemp = itemp->nextp()) {
                const AstModportVarRef* const mvarp = VN_CAST(itemp, ModportVarRef);
                if (mvarp && mvarp->exprp()) exprPortNames.emplace(mvarp->name());
            }
            m_statep->exportBody(bodyp, {portName, modportp});
        }
        for (AstNode* const declp : nodep->declspList()) {
            // Skip port declarations -- they already exist in the prototype
            if (const AstVar* const varp = VN_CAST(declp, Var)) {
                if (varp->isIO()) continue;
            }
            // Clone this declaration and rewrite port references
            AstNode* const newDeclp = declp->cloneTree(false);
            rewriteIfacePortRefsSingle(newDeclp, portName, exprPortNames);
            bodyp->addDeclsp(newDeclp);
        }
        for (AstNodeStmt* const stmtp : nodep->stmtspList()) {
            // Clone this statement and rewrite port references
            AstNodeStmt* const newStmtp = stmtp->cloneTree(false);
            rewriteIfacePortRefsSingle(newStmtp, portName, exprPortNames);
            bodyp->addStmtsp(newStmtp);
        }
        protoTaskp->addStmtsp(bodyp);
        // Mark prototype as no longer prototype (it has a body now)
        protoTaskp->prototype(false);
        if (m_statep->existsNodeSym(protoTaskp)) {
            // The interface was visited first, so the body needs its symbols now
            VL_RESTORER(m_modSymp);
            VL_RESTORER(m_curSymp);
            VL_RESTORER(m_ftaskp);
            m_modSymp = m_statep->getNodeSym(ifaceModp);
            m_curSymp = m_statep->getNodeSym(protoTaskp);
            m_ftaskp = protoTaskp;
            iterate(bodyp);
        }
        // Delete the out-of-block task from the module
        nodep->unlinkFrBack();
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    // The modport of an interface, if it exports a task/function
    static AstModport* exportingModport(AstNodeModule* ifaceModp, const string& modportName,
                                        const string& ftaskName) {
        for (AstNode* itemp = ifaceModp->stmtsp(); itemp; itemp = itemp->nextp()) {
            AstModport* const modportp = VN_CAST(itemp, Modport);
            if (!modportp || modportp->name() != modportName) continue;
            for (const AstNode* mpItemp = modportp->varsp(); mpItemp; mpItemp = mpItemp->nextp()) {
                const AstModportFTaskRef* const ftaskRefp = VN_CAST(mpItemp, ModportFTaskRef);
                if (ftaskRefp && ftaskRefp->isExport() && ftaskRefp->name() == ftaskName) {
                    return modportp;
                }
            }
        }
        return nullptr;
    }
    // Rewrite AstDot nodes where lhsp is AstParseRef with the port name
    // to just the rhsp (stripping the port prefix), unless the rhsp names an expression port.
    static void rewriteIfacePortRefsSingle(AstNode* nodep, const string& portName,
                                           const std::unordered_set<std::string>& exprPortNames) {
        if (!nodep) return;
        // Check if this is a non-colon Dot with lhs matching portName
        if (AstDot* const dotp = VN_CAST(nodep, Dot)) {
            if (!dotp->colon()) {
                const AstParseRef* const lhsRefp = VN_CAST(dotp->lhsp(), ParseRef);
                // The name after the port, also when selected from, as in 'port.x[i]'
                const AstNode* namep = dotp->rhsp();
                while (const AstNodePreSel* const selp = VN_CAST(namep, NodePreSel)) {
                    namep = selp->fromp();
                }
                const AstParseRef* const rhsRefp = VN_CAST(namep, ParseRef);
                if (lhsRefp && lhsRefp->name() == portName
                    && !(rhsRefp && exprPortNames.count(rhsRefp->name()))) {
                    UINFO(5, "   rewriteIfacePortRefs: stripping port prefix from " << dotp);
                    AstNode* const rhsp = dotp->rhsp()->unlinkFrBack();
                    dotp->replaceWith(rhsp);
                    VL_DO_DANGLING(dotp->deleteTree(), dotp);
                    rewriteIfacePortRefsSingle(rhsp, portName, exprPortNames);
                    return;
                }
            }
        }
        // Recurse into all children
        for (AstNode* childp : {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (AstNode* const subp : VNList<AstNode>{childp}) {
                rewriteIfacePortRefsSingle(subp, portName, exprPortNames);
            }
        }
    }

    void visit(AstNodeFTask* nodep) override {  // FindVisitor::
        // NodeTask: Remember its name for later resolution
        UINFO(5, "   " << nodep);
        UASSERT_OBJ(m_curSymp && m_modSymp, nodep, "Function/Task not under module?");
        if (nodep->name() == "new") m_explicitNew = true;
        // Handle out-of-block interface method definition (IEEE 25.8)
        if (!nodep->ifacePortName().empty() && m_statep->forPrimary()) {
            m_ifaceMethodDefs.emplace(nodep->ifacePortName(), nodep->name());
            moveIfaceExportBody(nodep);
            return;  // Task has been deleted
        }
        // Remember the existing symbol table scope
        VL_RESTORER(m_classOrPackagep);
        VL_RESTORER(m_curSymp);
        VSymEnt* upSymp = m_curSymp;

        if (VN_IS(m_curSymp->nodep(), Class)) {
            if (VN_AS(m_curSymp->nodep(), Class)->isInterfaceClass() && !nodep->pureVirtual()
                && !nodep->isConstructor()) {
                nodep->v3error("Interface class functions must be pure virtual"
                               << " (IEEE 1800-2023 8.26): " << nodep->prettyNameQ());
            }
            if (m_statep->forPrimary()
                && (nodep->name() == "randomize" || nodep->name() == "srandom")) {
                nodep->v3error(nodep->prettyNameQ()
                               << " is a predefined class method; redefinition not allowed"
                                  " (IEEE 1800-2023 18.6.3)");
            }
        }
        // Change to appropriate package if extern declaration (vs definition)
        if (nodep->classOrPackagep()) {
            AstClass* const classp
                = VN_CAST(resolveExternScope(m_curSymp, nodep->classOrPackagep(), true), Class);
            if (!classp) {
                nodep->v3error("Extern declaration's scope is not a defined class");
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                return;
            }
            m_curSymp = m_statep->getNodeSym(classp);
            upSymp = m_curSymp;
            moveExternFuncDecl(nodep, classp);
        }
        // Set the class as package for iteration
        if (VN_IS(m_curSymp->nodep(), Class)) {
            m_classOrPackagep = VN_AS(m_curSymp->nodep(), Class);
        }
        // Create symbol table for the task's vars
        const string name = (nodep->isExternProto() ? "extern "s : ""s) + nodep->name();
        m_curSymp = m_statep->insertBlock(m_curSymp, name, nodep, m_classOrPackagep);
        m_curSymp->fallbackp(upSymp);
        // Explicit insert required, as the var name shadows the upper level's task name
        AstVar* const fvarp = nodep->fvarp();
        if (fvarp && !m_statep->forScopeCreation()) {
            m_statep->insertSym(m_curSymp, fvarp->name(), fvarp, nullptr /*classOrPackagep*/);
        }
        VL_RESTORER(m_ftaskp);
        m_ftaskp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstNodeSchema* nodep) override {  // FindVisitor::
        VL_RESTORER(m_curSymp);
        m_curSymp = m_statep->insertBlock(m_curSymp, nodep->name(), nodep, m_classOrPackagep);
        // Mark formal ports as port-checked so the primary resolve pass does not
        // flag them with "does not appear in port list"
        for (AstNode* const declp : nodep->declspList()) {
            if (AstVar* const varp = VN_CAST(declp, Var)) varp->user4(true);
        }
        iterateChildren(nodep);
    }
    void visit(AstClocking* nodep) override {  // FindVisitor::
        VL_RESTORER(m_clockingp);
        m_clockingp = nodep;
        iterate(nodep->sentreep());
        iterateAndNextNull(nodep->itemsp());
        // If the block has no name, one cannot reference the clockvars
        VSymEnt* itSymp = nullptr;
        if (nodep->isGlobal()) {
            if (m_statep->forPrimary()) {  // else flattening may see two globals
                m_statep->checkDuplicate(m_curSymp, nodep, "__024global_clock");
                itSymp = m_statep->insertBlock(m_curSymp, "__024global_clock", nodep,
                                               m_classOrPackagep);
                itSymp->fallbackp(nullptr);
            }
            // The name by which instances below find the event
            if (itSymp) {
                m_curSymp->reinsert(AstClocking::globalEventName(), itSymp);
            } else {
                m_statep
                    ->insertBlock(m_curSymp, AstClocking::globalEventName(), nodep,
                                  m_classOrPackagep)
                    ->fallbackp(nullptr);
            }
        }
        if (!nodep->name().empty()) {
            itSymp = m_statep->insertBlock(m_curSymp, nodep->name(), nodep, m_classOrPackagep);
            itSymp->fallbackp(nullptr);
        }
        if (itSymp) {
            VL_RESTORER(m_curSymp);
            m_curSymp = itSymp;
            iterateAndNextNull(nodep->itemsp());
        }
    }
    void visit(AstClockingItem* nodep) override {  // FindVisitor::
        if (nodep->varp()) {
            if (m_curSymp->nodep() == m_clockingp) iterate(nodep->varp());
            return;
        }
        std::string varname;
        AstNodeDType* dtypep;
        if (AstAssign* const assignp = nodep->assignp()) {
            AstNodeExpr* const rhsp = assignp->rhsp()->unlinkFrBack();
            dtypep = new AstRefDType{nodep->fileline(), AstRefDType::FlagTypeOfExpr{},
                                     rhsp->cloneTree(false)};
            nodep->exprp(rhsp);
            varname = assignp->lhsp()->name();
            VL_DO_DANGLING(assignp->unlinkFrBack()->deleteTree(), assignp);
        } else {
            AstNodeExpr* const refp = nodep->exprp();
            const VSymEnt* foundp = m_curSymp->findIdFallback(refp->name());
            if (!foundp || !foundp->nodep()) {
                refp->v3error("Corresponding variable " << refp->prettyNameQ()
                                                        << " does not exist");
                VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
                return;
            }
            varname = refp->name();
            dtypep = VN_AS(foundp->nodep(), Var)->childDTypep()->cloneTree(false);
        }
        AstVar* const newvarp = new AstVar{nodep->fileline(), VVarType::MODULETEMP, varname,
                                           VFlagChildDType{}, dtypep};
        newvarp->lifetime(VLifetime::STATIC_EXPLICIT);
        nodep->varp(newvarp);
        iterate(nodep->exprp());
    }
    void visit(AstConstraint* nodep) override {  // FindVisitor::
        if (VN_IS(m_curSymp->nodep(), Class)
            && VN_AS(m_curSymp->nodep(), Class)->isInterfaceClass()) {
            nodep->v3error("Interface class cannot contain constraints (IEEE 1800-2023 8.26): "
                           << nodep->prettyNameQ() << ".");
        }
        VL_RESTORER(m_curSymp);
        // Change to appropriate package if extern declaration (vs definition)
        VSymEnt* upSymp = m_curSymp;
        if (nodep->classOrPackagep()) {
            AstClass* const classp
                = VN_CAST(resolveExternScope(m_curSymp, nodep->classOrPackagep(), true), Class);
            if (!classp) {
                nodep->v3error("Extern declaration's scope is not a defined class");
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                return;
            }
            m_curSymp = m_statep->getNodeSym(classp);
            upSymp = m_curSymp;
            // Move it to its prototype, whose place in the class sets the priority of its soft
            // constraints (IEEE 1800-2023 18.5.13.1)
            nodep->unlinkFrBack();
            if (VSymEnt* const protoSymp = m_curSymp->findIdFlat("extern " + nodep->name())) {
                protoSymp->nodep()->addNextHere(nodep);
            } else {
                classp->addMembersp(nodep);
            }
            nodep->classOrPackagep()->unlinkFrBack()->deleteTree();
        }
        // Set the class as package for iteration
        const string name = (nodep->isExternProto() ? "extern "s : ""s) + nodep->name();
        m_curSymp = m_statep->insertBlock(upSymp, name, nodep, m_classOrPackagep);
        iterateChildren(nodep);
    }
    void visit(AstVar* nodep) override {  // FindVisitor::
        // Var: Remember its name for later resolution
        UASSERT_OBJ(m_curSymp && m_modSymp, nodep, "Var not under module?");
        // A genvar does not exist after elaboration (IEEE 1800-2023 27.4)
        if (nodep->isGenVar() && !m_statep->forPrimary()) return;
        iterateChildren(nodep);
        if (VN_IS(m_curSymp->nodep(), Class)
            && VN_AS(m_curSymp->nodep(), Class)->isInterfaceClass() && !nodep->isParam()) {
            nodep->v3error("Interface class cannot contain non-parameter members"
                           << " (IEEE 1800-2023 8.26): " << nodep->prettyNameQ());
        }
        if (!m_statep->forScopeCreation()) {
            // Find under either a task or the module's vars
            const VSymEnt* foundp = m_curSymp->findIdFallback(nodep->name());
            if (!foundp && m_modSymp && nodep->name() == m_modSymp->nodep()->name()) {
                foundp = m_modSymp;  // Conflicts with modname?
            }
            AstVar* const findvarp = foundp ? VN_CAST(foundp->nodep(), Var) : nullptr;
            // clocking items can have duplicate names (inout)
            if (findvarp && VN_IS(findvarp->backp(), ClockingItem)
                && VN_IS(nodep->backp(), ClockingItem)) {
                AstClockingItem* const itemp = VN_AS(nodep->backp(), ClockingItem);
                AstClockingItem* const finditemp = VN_AS(findvarp->backp(), ClockingItem);
                UINFO(4, "ClockCompl: " << itemp << " ;; " << finditemp);
                UINFO(4, "ClockCompV: " << nodep << " ;; " << findvarp);
                if (*itemp->exprp()->fileline() == *finditemp->exprp()->fileline()) {
                    UASSERT_OBJ(finditemp->direction() == VDirection::INPUT
                                    && itemp->direction() == VDirection::OUTPUT,
                                itemp, "Input after output?");
                    // pretend nothing found and rename
                    foundp = nullptr;
                    nodep->name("__Voutput_" + nodep->name());
                    finditemp->outputp(itemp);
                }
            }
            bool ins = false;
            if (!foundp) {
                ins = true;
            } else if (!findvarp && m_curSymp->findIdFlat(nodep->name()) && !foundp->imported()) {
                nodep->v3error("Unsupported in C: Variable has same name as "
                               << LinkDotState::nodeTextType(foundp->nodep()) << ": "
                               << nodep->prettyNameQ());
            } else if (m_statep->forPrimary() && LinkDotState::isPathBound(findvarp)
                       && LinkDotState::isPathBound(nodep)) {
                ins = true;  // See LinkDotState::checkDuplicate
            } else if (findvarp != nodep) {
                UINFO(4, "DupVar: " << nodep << " ;; " << foundp->nodep());
                UINFO(4, "    found  cur=se" << cvtToHex(m_curSymp) << " ;; parent=se"
                                             << cvtToHex(foundp->parentp()));
                if (foundp->parentp() == m_curSymp  // Only when on same level
                    && !foundp->imported()) {  // and not from package
                    if (VN_IS(m_curSymp->nodep(), Clocking)) {
                        nodep->v3error("Multiple clockvars with the same name not allowed");
                        return;
                    }
                    const bool nansiBad
                        = (((findvarp->isDeclTyped() || findvarp->isNet())
                            && (nodep->isDeclTyped() || nodep->isNet()))
                           || (findvarp->isIO() && nodep->isIO())  // e.g. !(output && output)
                           || findvarp->gotNansiType());  // e.g. int x && int x
                    const bool ansiBad
                        = findvarp->isAnsi() || nodep->isAnsi();  // dup illegal with ANSI
                    if (ansiBad || nansiBad) {
                        bool ansiWarn = ansiBad && !nansiBad;
                        if (ansiWarn) {
                            static int s_didAnsiWarn = false;
                            if (s_didAnsiWarn++) ansiWarn = false;
                        }
                        nodep->v3error("Duplicate declaration of signal: "
                                       << nodep->prettyNameQ() << '\n'
                                       << (ansiWarn ? nodep->warnMore()
                                                          + "... note: ANSI ports must have"
                                                            " type declared with the I/O"
                                                            " (IEEE 1800-2023 23.2.2.2)\n"
                                                    : "")
                                       << nodep->warnContextPrimary() << '\n'
                                       << findvarp->warnOther()
                                       << "... Location of original declaration\n"
                                       << findvarp->warnContextSecondary());
                        // Combining most likely reduce other errors
                        findvarp->combineType(nodep);
                        findvarp->fileline()->modifyStateInherit(nodep->fileline());
                    } else {
                        findvarp->combineType(nodep);
                        findvarp->fileline()->modifyStateInherit(nodep->fileline());
                        findvarp->gotNansiType(true);
                        // E.g. "output o; wire #1 o;"
                        if (nodep->delayp()) findvarp->delayp(nodep->delayp()->unlinkFrBack());
                        UASSERT_OBJ(nodep->subDTypep(), nodep, "Var has no type");
                        // Signed on either declaration applies to both (IEEE 1800-2023 23.2.2.1)
                        if (nodep->subDTypep()->numeric().isSigned()
                            || findvarp->subDTypep()->numeric().isSigned()) {
                            nodep->subDTypep()->numeric(VSigning{true});
                            findvarp->subDTypep()->numeric(VSigning{true});
                        }
                        AstNodeDType* const varDtp = findvarp->subDTypep();
                        AstNodeDType* const otherDtp = nodep->subDTypep();
                        if (varDtp
                            && (VN_IS(varDtp, BasicDType)
                                && VN_AS(varDtp, BasicDType)->implicit())) {
                            // Then have "input foo" and "real foo" so the
                            // dtype comes from the other side.
                            VL_DO_DANGLING(varDtp->unlinkFrBack()->deleteTree(), varDtp);
                            findvarp->childDTypep(otherDtp->unlinkFrBack());
                        } else if (!m_statep->forScopeCreation() && otherDtp && varDtp
                                   && !(VN_IS(otherDtp, BasicDType)
                                        && VN_AS(otherDtp, BasicDType)->implicit())) {
                            // otherDtp and varDtp both non-nullptr and neither are implicit
                            // Can't compare dtypes now as might contain parameters,
                            // defer to V3Width
                            AstAttrOf* const newp
                                = new AstAttrOf{otherDtp->fileline(), VAttrType::VAR_PORT_DTYPE,
                                                otherDtp->unlinkFrBack()};
                            findvarp->addAttrsp(newp);
                        }
                    }
                    VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
                } else {
                    // User can disable the message at either point
                    if (!(m_ftaskp && m_ftaskp->dpiImport())
                        && (!m_ftaskp || m_ftaskp != foundp->nodep())  // Not the function's
                                                                       // variable hiding function
                        && foundp != m_genForVarSymp  // Not the implicit localparam's genvar
                        && !nodep->fileline()->warnIsOff(V3ErrorCode::VARHIDDEN)
                        && !foundp->nodep()->fileline()->warnIsOff(V3ErrorCode::VARHIDDEN)) {
                        nodep->v3warn(VARHIDDEN,
                                      "Declaration of signal hides declaration in upper scope: "
                                          << nodep->prettyNameQ() << '\n'
                                          << nodep->warnContextPrimary() << '\n'
                                          << foundp->nodep()->warnOther()
                                          << "... Location of original declaration\n"
                                          << foundp->nodep()->warnContextSecondary());
                    }
                    ins = true;
                }
            }
            if (ins) {
                if (m_statep->forPrimary() && nodep->isGParam()
                    && VN_IS(m_modSymp->nodep(), Module)
                    && (m_statep->rootEntp()->nodep() == m_modSymp->parentp()->nodep())) {
                    // This is the toplevel module. Check for command line overwrites of parameters
                    // We first search if the parameter is overwritten and then replace it with a
                    // new value.
                    if (v3Global.opt.hasParameter(nodep->name())) {
                        const string svalue = v3Global.opt.parameter(nodep->name());
                        if (AstConst* const valuep
                            = AstConst::parseParamLiteral(nodep->fileline(), svalue)) {
                            UINFO(9, "       replace parameter " << nodep);
                            UINFO(9, "       with " << valuep);
                            if (nodep->valuep()) pushDeletep(nodep->valuep()->unlinkFrBack());
                            nodep->valuep(valuep);
                            // Do not warn ENUMVALUE when overriding an enum param from the cli.
                            nodep->fileline()->warnOff(V3ErrorCode::ENUMVALUE, true);
                        }
                    }
                }
                m_statep->insertSym(m_curSymp, nodep->name(), nodep, m_classOrPackagep);
                if (m_statep->forPrimary() && nodep->isGParam() && !nodep->isInternal()) {
                    ++m_paramNum;
                    VSymEnt* const symp
                        = m_statep->insertSym(m_curSymp, "__paramNumber" + cvtToStr(m_paramNum),
                                              nodep, m_classOrPackagep);
                    symp->exported(false);
                }
            }
        }
    }
    void visit(AstTypedef* nodep) override {  // FindVisitor::
        UASSERT_OBJ(m_curSymp, nodep, "Typedef not under module/package/$unit");
        if (VN_IS(m_classOrPackagep, Class)) nodep->isUnderClass(true);
        iterateChildren(nodep);
        m_statep->insertSym(m_curSymp, nodep->name(), nodep, m_classOrPackagep);
    }
    void visit(AstTypedefFwd* nodep) override {  // FindVisitor::
        UASSERT_OBJ(m_curSymp, nodep, "Typedef not under module/package/$unit");
        iterateChildren(nodep);
        // No need to insert, only the real typedef matters, but need to track for errors
        nodep->user1p(m_curSymp);
    }
    void visit(AstNodeUOrStructDType* nodep) override {  // FindVisitor::
        UASSERT_OBJ(m_curSymp, nodep, "Struct/union dtype not under module/package/$unit");
        VL_RESTORER(m_curSymp);
        m_curSymp = m_statep->insertBlock(m_curSymp, "__Vdtype" + cvtToStr(nodep->uniqueNum()),
                                          nodep, m_classOrPackagep);
        iterateChildren(nodep);
    }
    void visit(AstMemberDType* nodep) override {  // FindVisitor::
        iterateChildren(nodep);
        noteVirtIfacesVia(nodep->subDTypep());
        m_statep->insertSym(m_curSymp, nodep->name(), nodep, m_classOrPackagep);
    }
    void visit(AstParamTypeDType* nodep) override {  // FindVisitor::
        UASSERT_OBJ(m_curSymp, nodep, "Parameter type not under module/package/$unit");

        // Replace missing param types with provided hierarchical type params.
        if (!m_hierParamsName.empty()) {
            if (const VSymEnt* const typedefEntp = m_curSymp->findIdFallback(m_hierParamsName)) {
                const AstModule* modp = VN_CAST(typedefEntp->nodep(), Module);

                for (const AstNode* const stmtp :
                     VNList<AstNode>{modp ? modp->stmtsp() : nullptr}) {
                    const AstTypedef* tdefp = VN_CAST(stmtp, Typedef);

                    if (tdefp && tdefp->name() == nodep->name() && m_statep->forPrimary()) {
                        UINFO(8, "Replacing type of" << nodep << "  -->with " << tdefp);
                        AstNodeDType* const newDtp = tdefp->childDTypep();
                        AstNodeDType* const oldDtp = nodep->childDTypep();

                        oldDtp->replaceWith(newDtp->cloneTree(false));
                        VL_DO_DANGLING(oldDtp->deleteTree(), oldDtp);
                    }
                }
            }
        }

        iterateChildren(nodep);
        noteVirtIfacesVia(nodep->subDTypep());
        m_statep->insertSym(m_curSymp, nodep->name(), nodep, m_classOrPackagep);
        if (m_statep->forPrimary() && nodep->isGParam()) {
            ++m_paramNum;
            VSymEnt* const symp = m_statep->insertSym(
                m_curSymp, "__paramNumber" + cvtToStr(m_paramNum), nodep, m_classOrPackagep);
            symp->exported(false);
        }
    }
    void visit(AstCFunc* nodep) override {  // FindVisitor::
        // For dotted resolution, ignore all AstVars under functions, otherwise shouldn't exist
        UASSERT_OBJ(!m_statep->forScopeCreation(), nodep, "No CFuncs expected in tree yet");
    }
    void visit(AstEnumItem* nodep) override {  // FindVisitor::
        // EnumItem: Remember its name for later resolution
        iterateChildren(nodep);
        // Find under either a task or the module's vars
        const VSymEnt* foundp = m_curSymp->findIdFallback(nodep->name());
        if (!foundp && m_modSymp && nodep->name() == m_modSymp->nodep()->name()) {
            foundp = m_modSymp;  // Conflicts with modname?
        }
        AstEnumItem* const findvarp = foundp ? VN_CAST(foundp->nodep(), EnumItem) : nullptr;
        bool ins = false;
        if (!foundp) {
            ins = true;
        } else if (findvarp != nodep) {
            UINFO(4, "DupVar: " << nodep << " ;; " << foundp);
            if (foundp->parentp() == m_curSymp  // Only when on same level
                && !foundp->imported()) {  // and not from package
                nodep->v3error("Duplicate declaration of enum value: "
                               << nodep->prettyName() << '\n'
                               << nodep->warnContextPrimary() << '\n'
                               << foundp->nodep()->warnOther()
                               << "... Location of original declaration\n"
                               << foundp->nodep()->warnContextSecondary());
            } else {
                // User can disable the message at either point
                if (!nodep->fileline()->warnIsOff(V3ErrorCode::VARHIDDEN)
                    && !foundp->nodep()->fileline()->warnIsOff(V3ErrorCode::VARHIDDEN)) {
                    nodep->v3warn(VARHIDDEN,
                                  "Declaration of enum value hides declaration in upper scope: "
                                      << nodep->prettyName() << '\n'
                                      << nodep->warnContextPrimary() << '\n'
                                      << foundp->nodep()->warnOther()
                                      << "... Location of original declaration\n"
                                      << foundp->nodep()->warnContextSecondary());
                }
                ins = true;
            }
        }
        if (ins) m_statep->insertSym(m_curSymp, nodep->name(), nodep, m_classOrPackagep);
    }
    void visit(AstPackageImport* nodep) override {  // FindVisitor::
        UINFO(4, "  Link: " << nodep);
        if (!nodep->packagep()) return;  // Errored in V3LinkCells
        VSymEnt* const srcp = m_statep->getNodeSym(nodep->packagep());
        if (nodep->name() == "*") {
            if (nodep->packagep() != v3Global.rootp()->stdPackagep()) {
                if (m_curSymp == m_statep->dunitEntp()) {
                    nodep->v3warn(IMPORTSTAR,
                                  "'import::*' in $unit scope may pollute global namespace");
                }
            }
        } else if (!nodep->resolvedClassp()) {
            VSymEnt* const impp = srcp->findIdFlatNoRef(nodep->name());
            if (!impp) {
                nodep->v3error("Import object not found: " << nodep->prettyPkgNameQ());
            } else if (!impp->exported()) {
                // Names a package imports are only visible if it exports them
                nodep->v3error("Import object not exported by package: '"
                               << nodep->packagep()->prettyName() << "::" << nodep->prettyName()
                               << "' (IEEE 1800-2023 26.6)");
            } else if (nodep->resolvedClassp()) {
                UASSERT_OBJ(nodep->resolvedClassp()->classOrPackageSkipp() == impp->nodep(), nodep,
                            "Import should resolve to the same node");
            } else if (AstClass* const classp = VN_CAST(impp->nodep(), Class)) {
                nodep->resolvedClassp(
                    new AstClassOrPackageRef{nodep->fileline(), classp->name(), classp, nullptr});
            }
        }
        // All files share $unit, but may be separate compilation units (IEEE 1800-2023 3.12.1),
        // so its imports are not checked for conflicts
        m_curSymp->importFromPackage(srcp, nodep->name(), m_curSymp != m_statep->dunitEntp());
        UINFO(9, "    Link Done: " << nodep);
        // No longer needed, but can't delete until any multi-instantiated modules are expanded
    }
    void visit(AstPackageExport* nodep) override {  // FindVisitor::
        UINFO(9, "  Link: " << nodep);
        if (!nodep->packagep()) return;  // Errored in V3LinkCells
        VSymEnt* const srcp = m_statep->getNodeSym(nodep->packagep());
        if (nodep->name() != "*") {
            VSymEnt* const impp = srcp->findIdFlatNoRef(nodep->name());
            if (!impp) {
                nodep->v3error("Export object not found: '" << nodep->packagep()->prettyName()
                                                            << "::" << nodep->prettyName() << "'");
            }
        }
        m_exportps.push_back(nodep);
        UINFO(9, "    Link Done: " << nodep);
        // No longer needed, but can't delete until any multi-instantiated modules are expanded
    }
    void visit(AstPackageExportStarStar* nodep) override {  // FindVisitor::
        UINFO(4, "  Link: " << nodep);
        m_exportps.push_back(nodep);
        // No longer needed, but can't delete until any multi-instantiated modules are expanded
    }

    // Scope of a foreach loop or constraint, declaring the loop variables of 'headerp'
    void visitForeach(AstNode* nodep, AstForeachHeader* headerp) {
        // Symbol table needs nodep->name() as the index variable's name
        VL_RESTORER(m_curSymp);
        {
            ++m_modWithNum;
            m_curSymp = m_statep->insertBlock(m_curSymp, "__Vforeach" + cvtToStr(m_modWithNum),
                                              nodep, m_classOrPackagep);
            m_curSymp->fallbackp(VL_RESTORER_PREV(m_curSymp));
            // The array without element selects, e.g. 'a' in 'foreach (a[i][j])'
            const AstNode* arrayp = headerp->fromp();
            while (const AstNodePreSel* const selp = VN_CAST(arrayp, NodePreSel)) {
                arrayp = selp->fromp();
            }
            const AstParseRef* const arrayRefp = VN_CAST(arrayp, ParseRef);
            for (AstNode* const argp : headerp->elementspList()) {
                AstVar* argrefp = nullptr;
                if (AstParseRef* const parserefp = VN_CAST(argp, ParseRef)) {
                    if (arrayRefp && arrayRefp->name() == parserefp->name()) {
                        parserefp->v3error("Foreach loop variable has the same name as the array: "
                                           << parserefp->prettyNameQ()
                                           << " (IEEE 1800-2023 12.7.3)");
                    }
                    // IEEE 1800-2023 12.7.3: foreach loop variable type shall be int (2-state)
                    // This might get changed in V3Width when types resolve (e.g., for assoc
                    // arrays)
                    argrefp = new AstVar{parserefp->fileline(), VVarType::BLOCKTEMP,
                                         parserefp->name(), argp->findIntDType()};
                    argrefp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
                    parserefp->replaceWith(argrefp);
                    VL_DO_DANGLING(parserefp->deleteTree(), parserefp);
                    // Insert argref's name into symbol table
                    m_statep->insertSym(m_curSymp, argrefp->name(), argrefp, nullptr);
                } else if (const auto largrefp = VN_CAST(argp, Var)) {
                    argrefp = largrefp;
                    // Insert argref's name into symbol table
                    m_statep->insertSym(m_curSymp, argrefp->name(), argrefp, nullptr);
                } else if (VN_IS(argp, Empty)) {
                } else {
                    argp->v3error("'foreach' loop variable expects simple variable name");
                }
            }
            iterateChildren(nodep);
        }
    }
    void visit(AstForeach* nodep) override {  // FindVisitor::
        visitForeach(nodep, nodep->headerp());
    }
    void visit(AstConstraintForeach* nodep) override {  // FindVisitor::
        visitForeach(nodep, nodep->headerp());
    }

    void visit(AstRandSequence* nodep) override {
        VL_RESTORER(m_curSymp);
        m_curSymp = m_statep->insertBlock(m_curSymp, nodep->name(), nodep, m_classOrPackagep);
        iterateChildren(nodep);
    }
    void visit(AstRSProd* nodep) override {
        VL_RESTORER(m_curSymp);
        m_curSymp = m_statep->insertBlock(m_curSymp, nodep->name(), nodep, m_classOrPackagep);
        if (nodep->fvarp())
            nodep->fvarp()->v3warn(E_UNSUPPORTED,
                                   "Unsupported: randsequence production function variable");
        // Mark formal ports as port-checked so the primary resolve pass does not
        // flag them with "does not appear in port list" -- V3RandSequence will
        // later move them onto the generated task as real input ports.
        for (AstVar* const varp : nodep->portspList()) varp->user4(true);
        iterateChildren(nodep);
    }

    void visit(AstWithParse* nodep) override {  // FindVisitor::
        // Change WITHPARSE(FUNCREF, equation) to FUNCREF(WITH(equation))
        AstNodeFTaskRef* funcrefp = VN_CAST(nodep->funcrefp(), NodeFTaskRef);
        if (const AstDot* const dotp = VN_CAST(nodep->funcrefp(), Dot))
            funcrefp = VN_CAST(dotp->rhsp(), NodeFTaskRef);
        UASSERT_OBJ(funcrefp, nodep, "'with' only can operate on a function/task");
        string name = funcrefp->name() == "randomize" ? "__Vrandwith_obj" : "item";
        FileLine* argFl = nodep->fileline();
        AstArg* const argsp = funcrefp->argsp();
        if (argsp) {
            argsp->unlinkFrBackWithNext();
            if (funcrefp->name() != "randomize") {
                if (const auto parserefp = VN_CAST(argsp->exprp(), ParseRef)) {
                    name = parserefp->name();
                    argFl = parserefp->fileline();
                } else {
                    argsp->v3error("'with' function expects simple variable name");
                }
                if (argsp->nextp()) {
                    argsp->nextp()->v3error("'with' function expects only up to one argument");
                }
                VL_DO_DANGLING(argsp->deleteTree(), argsp);
            }
        }
        // Type depends on the method used, let V3Width figure it out later
        // 'with (...) { ... }' constraint_block form is randomize-only
        // (IEEE 1800-2023 7.12 vs. 18.7); array methods take 'with (expr)'.
        if (nodep->restricted() && funcrefp->name() != "randomize") {
            nodep->v3error("'with (...) { ... }' constraint block is only valid for"
                           " randomize() (IEEE 1800-2023 18.7)");
            funcrefp->addArgsp(argsp);
            nodep->replaceWith(nodep->funcrefp()->unlinkFrBack());
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            return;
        }
        const bool restrictedRandomize = nodep->restricted();
        if (nodep->exprsp() || nodep->constraintsp()
            || restrictedRandomize) {  // Else empty expression and pretend no "with"
            AstLambdaArgRef* const indexArgRefp
                = new AstLambdaArgRef{argFl, name + "__DOT__index", true};
            AstLambdaArgRef* const valueArgRefp = new AstLambdaArgRef{argFl, name, false};
            valueArgRefp->randomizeTarget(funcrefp->name() == "randomize");
            AstWith* const newp
                = new AstWith{nodep->fileline(), indexArgRefp, valueArgRefp, nullptr};
            // Harvest the identifier_list into AstWith; grammar guarantees AstParseRef.
            if (restrictedRandomize) {
                newp->restricted(true);
                while (AstNode* const itemp = nodep->exprsp()) {
                    newp->addRestrictedName(VN_AS(itemp, ParseRef)->name());
                    itemp->unlinkFrBack();
                    VL_DO_DANGLING(pushDeletep(itemp), itemp);
                }
            }
            AstNode* exprOrConstraintsp = nullptr;
            if (nodep->exprsp()) exprOrConstraintsp = nodep->exprsp()->unlinkFrBackWithNext();
            if (nodep->constraintsp())
                exprOrConstraintsp = AstNode::addNext(
                    exprOrConstraintsp, nodep->constraintsp()->unlinkFrBackWithNext());
            newp->addExprp(exprOrConstraintsp);  // addExprp() tolerates nullptr
            funcrefp->withp(newp);
        }
        funcrefp->addArgsp(argsp);
        nodep->replaceWith(nodep->funcrefp()->unlinkFrBack());
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }
    void visit(AstWith* nodep) override {  // FindVisitor::
        // Symbol table needs nodep->name() as the index variable's name
        // Iteration will pickup the AstVar we made under AstWith
        VL_RESTORER(m_curSymp);
        ++m_modWithNum;
        m_curSymp = m_statep->insertBlock(m_curSymp, "__Vwith" + cvtToStr(m_modWithNum), nodep,
                                          m_classOrPackagep);
        m_curSymp->fallbackp(VL_RESTORER_PREV(m_curSymp));
        UASSERT_OBJ(nodep->indexArgRefp(), nodep, "Missing lambda argref");
        UASSERT_OBJ(nodep->valueArgRefp(), nodep, "Missing lambda argref");
        // Insert argref's name into symbol table
        m_statep->insertSym(m_curSymp, nodep->valueArgRefp()->name(), nodep->valueArgRefp(),
                            nullptr);
        iterateChildren(nodep);
    }
    void visit(AstCoverWith* nodep) override {  // FindVisitor::
        // The range list is outside the scope of the filter, which declares 'item'
        iterateAndNextNull(nodep->subp());
        VL_RESTORER(m_curSymp);
        ++m_modWithNum;
        m_curSymp = m_statep->insertBlock(m_curSymp, "__VcoverWith" + cvtToStr(m_modWithNum),
                                          nodep, m_classOrPackagep);
        m_curSymp->fallbackp(VL_RESTORER_PREV(m_curSymp));
        iterateAndNextNull(nodep->itemp());
        iterateAndNextNull(nodep->filterp());
    }
    void visit(AstCoverCrossWith* nodep) override {  // FindVisitor::
        // The selection, the 'matches' count, and the cross items' types, of their coverpoints'
        // expressions with any nested scopes, are outside the filter's scope, which declares the
        // items.  As visit(AstVar) would resolve a type in the scope declaring its variable, the
        // items, generated and unique, are inserted directly.
        iterateAndNextNull(nodep->selectp());
        iterateAndNextNull(nodep->countp());
        for (AstVar* const varp : nodep->varspList()) { iterateAndNextNull(varp->childDTypep()); }
        VL_RESTORER(m_curSymp);
        ++m_modWithNum;
        m_curSymp = m_statep->insertBlock(m_curSymp, "__VcoverWith" + cvtToStr(m_modWithNum),
                                          nodep, m_classOrPackagep);
        m_curSymp->fallbackp(VL_RESTORER_PREV(m_curSymp));
        for (AstVar* const varp : nodep->varspList()) {
            m_statep->insertSym(m_curSymp, varp->name(), varp, m_classOrPackagep);
        }
        iterateAndNextNull(nodep->filterp());
    }

    void visit(AstNode* nodep) override { iterateChildren(nodep); }  // FindVisitor::

    void handleUnvisitedVirtIfaces() {
        AstNodeModule* const top = v3Global.rootp()->modulesp();
        m_curSymp = m_statep->getNodeSym(top);
        for (AstIface* ifacep : m_virtIfaces) {
            if (!ifacep->user4()) {  // virtual interface never assigned any actual interface
                m_statep->vifOnlyAdd(ifacep);
                // Create dummy cell to keep the virtual interface alive
                // (later stages assume that non-dead interface has associated cell)
                AstCell* const ifacecellp = new AstCell{ifacep->fileline(),
                                                        ifacep->fileline(),
                                                        "__VdummyInstOf" + ifacep->name(),
                                                        ifacep->name(),
                                                        nullptr,
                                                        nullptr,
                                                        nullptr};
                ifacecellp->modp(ifacep);
                top->addStmtsp(ifacecellp);

                iterate(ifacecellp);
            }
        }
    }

public:
    // CONSTRUCTORS
    LinkDotFindVisitor(AstNetlist* rootp, LinkDotState* statep)
        : m_statep{statep} {
        UINFO(4, __FUNCTION__ << ": ");
        iterate(rootp);

        if (!m_virtIfaces.empty()) handleUnvisitedVirtIfaces();
        for (AstScope* const scopep : m_scopes) scopep->modp()->addStmtsp(scopep);
        if (m_statep->forScopeCreation()) {
            V3Stats::addStat("LinkDot, Scope visits", m_statScopeVisits);
        }
        if (m_statep->forPrimary()) V3Stats::addStat("LinkDot, Instances", m_statInstances);
    }
    ~LinkDotFindVisitor() override = default;
};

//======================================================================

class LinkDotFindIfaceVisitor final : public VNVisitor {
    // NODE STATE
    //  *::user1p()             -> See LinkDotState

    // STATE - for current visit position (use VL_RESTORER)
    LinkDotState* const m_statep;  // State to pass between visitors, including symbol table
    AstNode* m_declp = nullptr;  // Current declaring object that may soon contain IfaceRefDType

    // METHODS
    const VSymEnt* findNonDeclSym(VSymEnt* symp, const string& name) {
        // Find if there is a symbol of given name, ignoring the node that is declaring
        // it (m_declp) itself.  Thus if searching for "ifc" (an interface):
        //
        // module x;  // Finishes here and finds the typedef
        //   typedef foo ifc;
        //   ifc ifc;   // symp starts pointing here, but matches m_declp
        while (symp) {
            const VSymEnt* const foundp = symp->findIdFlat(name);
            if (foundp && foundp->nodep() != m_declp) return foundp;
            symp = symp->fallbackp();
        }
        return nullptr;
    }

    // VISITORS
    void visit(AstRefDType* nodep) override {  // FindIfaceVisitor::
        if (m_statep->forPrimary() && !nodep->classOrPackagep()) {
            UINFO(9, "  FindIfc: " << nodep);
            // If under a var, ignore the var itself as might be e.g. "intf intf;"
            // Critical tests:
            //   t_interface_param_genblk.v  // Checks this does make interface
            //   t_interface_hidden.v  // Checks this doesn't making interface when hidden
            if (m_statep->existsNodeSym(nodep)) {
                VSymEnt* symp = m_statep->getNodeSym(nodep);
                const VSymEnt* foundp = findNonDeclSym(symp, nodep->name());
                AstNode* foundNodep = nullptr;
                // This: v4make test_regress/t/t_interface_param_genblk.py --debug
                // --debugi-V3LinkDot 9 Passes with this commented out:
                if (foundp) foundNodep = foundp->nodep();
                if (!foundNodep) foundNodep = m_statep->findModuleSym(nodep->name());
                if (foundNodep) UINFO(9, "    Ifc foundNodep " << foundNodep);
                if (AstIface* const defp = VN_CAST(foundNodep, Iface)) {
                    // Must be found as module name, and not hidden/ by normal symbol (foundp)
                    AstIfaceRefDType* const newp
                        = new AstIfaceRefDType{nodep->fileline(), "", nodep->name()};
                    if (nodep->paramsp())
                        newp->addParamsp(nodep->paramsp()->unlinkFrBackWithNext());
                    newp->ifacep(defp);
                    newp->user1u(nodep->user1u());
                    UINFO(9, "    Resolved interface " << nodep << "  =>  " << defp);
                    nodep->replaceWith(newp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    return;
                }
            }
        }
        iterateChildren(nodep);
    }
    void visit(AstVar* nodep) override {  // FindIfaceVisitor::
        VL_RESTORER(m_declp);
        m_declp = nodep;
        iterateChildren(nodep);
        AstIfaceRefDType* const ifacerefp = LinkDotState::ifaceRefFromArray(nodep->subDTypep());
        if (ifacerefp && m_statep->existsNodeSym(nodep)) {
            // Can't resolve until interfaces and modport names are
            // known; see notes at top
            UINFO(9, "  FindIfc Var IfaceRef " << ifacerefp);
            if (!ifacerefp->isVirtual()) nodep->setIfaceRef();
            VSymEnt* const symp = m_statep->getNodeSym(nodep);
            m_statep->insertIfaceVarSym(symp);
        }
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }  // FindIfaceVisitor::

public:
    // CONSTRUCTORS
    LinkDotFindIfaceVisitor(AstNetlist* rootp, LinkDotState* statep)
        : m_statep{statep} {
        UINFO(4, __FUNCTION__ << ": ");
        iterate(rootp);
    }
    ~LinkDotFindIfaceVisitor() override = default;
};

//======================================================================

class LinkDotParamVisitor final : public VNVisitor {
    // NODE STATE
    //  *::user1p()             -> See LinkDotState
    //  *::user2p()             -> See LinkDotState
    //  *::user4()              -> See LinkDotState

    // STATE
    LinkDotState* const m_statep;  // State to pass between visitors, including symbol table
    AstNodeModule* m_modp = nullptr;  // Current module
    struct DefParamPin final {
        AstPin* pinp;  // Pin made for the last defparam
        const VSymEnt* cellSymp;  // Symbol of the instance its path resolved to
        // That defparam, if kept for V3Param to give the pin's value, or to check its target
        AstDefParam* defParamp;
        const VSymEnt* defSymp;  // Symbol of the scope of that defparam
        AstDefParam* ownValuep;  // Else that defparam, kept in case a later one drops it
        std::vector<AstPin*> altPinps;  // Copies of the pin for other generate alternatives
        bool keepLater;  // Whether to keep that pin for a defparam visited later, see prevLater
        bool lastInSource;  // Whether that defparam is the last in the source text visited
    };
    struct DefParamPins final {
        DefParamPin last;  // For the defparam visited last
        DefParamPin kept;  // For one visited before, kept as later in the source text
        FileLine* lastInSourcep = nullptr;  // Of the defparams visited, the last in source text
    };
    // Defparam pins made, by cell, parameter and recorded path
    std::map<std::tuple<const AstCell*, std::string, const AstVar*, std::string>, DefParamPins>
        m_defParamPins;
    std::vector<AstDefParam*> m_ownValueDefParams;  // Defparams kept as ownValuep
    std::unordered_map<const VSymEnt*, int> m_defParamScopeIds;  // Scopes of defparams, IDs
    // Current module or generate block, where implicit nets are declared (IEEE 1800-2023 6.10)
    const AstNode* m_scopep = nullptr;

    void pinImplicitExprRecurse(AstNode* nodep) {
        // Under a pin, Check interconnect expression for a pin reference or a concat.
        // Create implicit variable as needed
        if (VN_IS(nodep, Dot)) {  // Not creating a simple implied type,
            // and implying something else would just confuse later errors
        } else if (VN_IS(nodep, VarRef) || VN_IS(nodep, ParseRef)) {
            // To prevent user errors, we should only do single bit
            // implicit vars, however some netlists (MIPS) expect single
            // bit implicit wires to get created with range 0:0 etc.
            m_statep->implicitOkAdd(m_scopep, nodep->name());
        }
        // These are perhaps a little too generous, as a SELect of siga[sigb]
        // perhaps shouldn't create an implicit variable.  But, we've warned...
        else {
            if (AstNode* const refp = nodep->op1p()) pinImplicitExprRecurse(refp);
            if (AstNode* const refp = nodep->op2p()) pinImplicitExprRecurse(refp);
            if (AstNode* const refp = nodep->op3p()) pinImplicitExprRecurse(refp);
            if (AstNode* const refp = nodep->op4p()) pinImplicitExprRecurse(refp);
        }
        // Continue along a list (e.g. the terminals under AstImplicit), also after a reference
        if (AstNode* const refp = nodep->nextp()) pinImplicitExprRecurse(refp);
    }

    // VISITORS
    void visit(AstTypeTable*) override {}  // ParamVisitor::
    void visit(AstNodeModule* nodep) override {  // ParamVisitor::
        UINFO(5, "   " << nodep);
        if ((nodep->dead() || !nodep->user4()) && !nodep->hierParams()) {
            UINFO(4, "Mark dead module " << nodep);
            UASSERT_OBJ(!m_statep->forScopeCreation(), nodep,
                        "Dead module persisted past where should have removed");
            // Don't remove now, because we may have a tree of
            // parameterized modules with VARXREFs into the deleted module
            // region.  V3Dead should cleanup.
            // Downstream visitors up until V3Dead need to check for nodep->dead.
            nodep->dead(true);
            return;
        }
        VL_RESTORER(m_modp);
        VL_RESTORER(m_scopep);
        m_modp = nodep;
        m_scopep = nodep;
        iterateChildren(nodep);
    }
    void visit(AstGenBlock* nodep) override {  // ParamVisitor::
        VL_RESTORER(m_scopep);
        if (nodep->name() != "") m_scopep = nodep;
        iterateChildren(nodep);
    }
    void visit(AstPin* nodep) override {  // ParamVisitor::
        // Pin: Link to submodule's port
        // Deal with implicit definitions - do before Resolve visitor as may
        // be referenced above declaration
        if (nodep->exprp()  // Else specifically unconnected pin
            && !nodep->svImplicit()) {  // SV 19.11.3: .name pins don't allow implicit decls
            pinImplicitExprRecurse(nodep->exprp());
        }
    }
    // Return a defparam path, with generate loop indices, and set lookupPathr without them
    static string defParamPath(AstNode* nodep, string& lookupPathr) {
        // Return "" if unsupported, after reporting it
        if (const AstDot* const dotp = VN_CAST(nodep, Dot)) {
            string lhsLookupPath;
            const string lhs = defParamPath(dotp->lhsp(), lhsLookupPath);
            const string rhs = defParamPath(dotp->rhsp(), lookupPathr);
            if (lhs.empty() || rhs.empty()) return "";
            lookupPathr = lhsLookupPath + "." + lookupPathr;
            return lhs + "." + rhs;
        }
        if (const AstParseRef* const refp = VN_CAST(nodep, ParseRef)) {
            lookupPathr = refp->name();
            return lookupPathr;
        }
        const AstSelBit* const selp = VN_CAST(nodep, SelBit);
        if (!selp) {
            nodep->v3error("In defparam, instance select is not a bit select (IEEE 1800-2023 "
                           "A.9.3)");
            return "";
        }
        // The base may select too, for an element of a multidimensional instance array; the
        // index may be a negated literal, as not yet folded
        const AstNodeExpr* const basep = selp->fromp();
        const AstNegate* const negp = VN_CAST(selp->bitp(), Negate);
        const AstConst* const constp = VN_CAST(negp ? negp->lhsp() : selp->bitp(), Const);
        if (!(VN_IS(basep, ParseRef) || VN_IS(basep, SelBit)) || !constp
            || constp->num().isFourState() || constp->num().isOpaque() || constp->num().isNull()) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: defparam with instance select other than one integer"
                          " literal");
            return "";
        }
        int32_t value;
        if (!genvarValue(constp->num(), value)
            || (negp && value == std::numeric_limits<int32_t>::min())) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: defparam with instance select "
                                             << (negp ? "-" : "") << constp->num().ascii()
                                             << ", outside the 32-bit integer range of a genvar");
            return "";
        }
        const string base = defParamPath(selp->fromp(), lookupPathr);
        if (base.empty()) return "";
        return base + "[" + cvtToStr(negp ? -value : value) + "]";
    }
    // Set valuer to the genvar value a generate loop select selects: a genvar is a 32-bit integer
    // (IEEE 1800-2023 27.4), so a select of no more bits converts to one, and a wider select's
    // own value must be one; else return false
    static bool genvarValue(const V3Number& num, int32_t& valuer) {
        static constexpr int GENVAR_WIDTH = 32;
        if (num.width() <= GENVAR_WIDTH) {
            valuer = num.toSInt();
            return true;
        }
        const bool negative = num.isSigned() && num.isNegative();
        for (int bit = GENVAR_WIDTH - 1; bit < num.width(); ++bit) {
            if (num.bitIs1(bit) != negative) return false;
        }
        valuer = static_cast<int32_t>(num.edataWord(0));
        return true;
    }
    // A defparam path with the generate loop iterations and instance array elements it selects
    // named as once built
    static string iterationPath(const string& path) {
        string result;
        for (const string& name : VString::split(path, '.')) {
            size_t braPos = name.find('[');
            string built = name.substr(0, braPos);
            for (; braPos != string::npos; braPos = name.find('[', braPos + 1)) {
                built += "__BRA__" + AstNode::encodeNumber(std::stoll(name.substr(braPos + 1)))
                         + "__KET__";
            }
            result = VString::dot(result, ".", built);
        }
        return result;
    }
    // Return if the path selects exactly the generate loops in it, else report it
    static bool defParamIndicesOk(AstNode* nodep, const VSymEnt*& symr, const VSymEnt* defSymp) {
        // symr is the symbol the path resolved to; walk up one symbol per path component
        if (const AstDot* const dotp = VN_CAST(nodep, Dot)) {
            if (!defParamIndicesOk(dotp->rhsp(), symr, defSymp)) return false;
            return defParamIndicesOk(dotp->lhsp(), symr, defSymp);
        }
        const VSymEnt* const scopeSymp = symr;
        const AstNode* const scopep = symr->nodep();
        symr = symr->parentp();
        const AstGenBlock* const blockp = VN_CAST(scopep, GenBlock);
        const bool loop = blockp && blockp->genforp();
        if (VN_IS(nodep, SelBit) == loop && !(loop && isAboveSym(scopeSymp, defSymp))) {
            return true;
        }
        const AstCell* const cellp = VN_CAST(scopep, Cell);
        if (cellp && cellp->rangep() && VN_IS(nodep, SelBit)) {
            // An element of an arrayed instance (IEEE 1800-2023 23.10.1); V3Param matches the
            // indices to each element, and reports a defparam that names none
            return true;
        }
        if (loop && VN_IS(nodep, SelBit)) {
            // Other iterations' copies of the defparam would change a parameter outside them
            nodep->v3error("In defparam in generate loop "
                           << scopep->prettyNameQ()
                           << ", select of that loop (IEEE 1800-2023 23.10.1)");
        } else if (loop) {
            nodep->v3error("In defparam, generate loop " << scopep->prettyNameQ()
                                                         << " without a select");
        } else {
            nodep->v3error("In defparam, select of " << scopep->prettyNameQ()
                                                     << ", which is not a generate loop");
        }
        return false;
    }
    // Return a defparam path prefixed with the module and generate blocks it is in
    string defParamAnchoredPath(AstDefParam* nodep, const string& path) {
        // V3Param matches it against instances of that module, so the same path written in
        // different scopes names different instances
        const string firstPathName = path.substr(0, path.find('.'));
        const string firstName = firstPathName.substr(0, firstPathName.find('['));
        string baddot;
        VSymEnt* okSymp = nullptr;
        VSymEnt* const defSymp = m_statep->getNodeSym(nodep);
        const VSymEnt* symp
            = m_statep->findDotted(nodep->fileline(), defSymp, firstName, baddot, okSymp, true);
        // $root.top.x is top.x, as a top module has no other instance
        if (VN_IS(symp->nodep(), Netlist)) return path.substr(firstName.size() + 1);
        // Already anchored if it starts with the name of a module containing the defparam;
        // found by module name if the instance found is above and of a module of that name
        const AstCell* const firstCellp = VN_CAST(symp->nodep(), Cell);
        if (VN_IS(symp->nodep(), NodeModule)
            || (firstCellp && firstCellp->modp()->origName() == firstName
                && isAboveSym(symp, defSymp))) {
            return path;
        }
        string anchoredPath = path;
        for (symp = symp->parentp(); VN_IS(symp->nodep(), GenBlock); symp = symp->parentp()) {
            anchoredPath = symp->nodep()->name() + "." + anchoredPath;
        }
        // A module's symbols are under its instance's, but the top module's are not
        const AstCell* const cellp = VN_CAST(symp->nodep(), Cell);
        return (cellp ? cellp->modp() : VN_AS(symp->nodep(), NodeModule))->origName() + "."
               + anchoredPath;
    }
    // Symbol of the instance, or top module, whose scope contains the symbol, if any, else it
    // is in the compilation unit
    static const VSymEnt* instanceSym(const VSymEnt* symp) {
        for (; symp; symp = symp->parentp()) {
            if (VN_IS(symp->nodep(), Cell)) return symp;
            if (VN_IS(symp->nodep(), NodeModule)) {
                return VN_IS(symp->nodep(), Package) ? nullptr : symp;
            }
        }
        return nullptr;
    }
    // Return if a symbol is the given symbol or one of its parents
    static bool isAboveSym(const VSymEnt* symp, const VSymEnt* belowSymp) {
        for (; belowSymp; belowSymp = belowSymp->parentp()) {
            if (belowSymp == symp) return true;
        }
        return false;
    }
    static bool namedBySamePath(const VSymEnt* foundp, const VSymEnt* altp, size_t depth) {
        // Whether altp is reached by the same depth-component path as foundp, as opposed to
        // being a same-named entry of an alternative the path did not pass through
        for (; altp != foundp; --depth) {
            if (!depth) return false;
            foundp = foundp->parentp();
            altp = altp->parentp();
        }
        return true;
    }
    // Instances of the other generate alternatives named by the path to foundp, as V3Param keeps
    // at most one. Set nonCellAltr if one of the alternatives declares the name otherwise.
    static std::vector<AstCell*> defParamAltCells(const VSymEnt* foundp, const string& path,
                                                  bool& nonCellAltr) {
        std::vector<AstCell*> altCellps;
        const bool cell = VN_IS(foundp->nodep(), Cell);
        bool nonCell = !cell;
        const size_t depth = std::count(path.begin(), path.end(), '.') + 1;
        for (const VSymEnt* altp = foundp->shadowedp(); altp; altp = altp->shadowedp()) {
            if (!namedBySamePath(foundp, altp, depth)) continue;
            if (AstCell* const altCellp = VN_CAST(altp->nodep(), Cell)) {
                altCellps.push_back(altCellp);
            } else {
                nonCell = true;
            }
        }
        nonCellAltr = nonCell && (cell || !altCellps.empty());
        return altCellps;
    }
    // Return if a defparam path starts with a generate block, and also resolves without it
    bool defParamGenAlt(AstDefParam* nodep, const string& path) {
        // Only a block not containing the defparam; the path then necessarily resolves elsewhere.
        // Which applies is known once V3Param knows if the block is elaborated.
        VSymEnt* const defSymp = m_statep->getNodeSym(nodep);
        string baddot;
        VSymEnt* okSymp = nullptr;
        const VSymEnt* const genSymp = m_statep->findDotted(
            nodep->fileline(), defSymp, path.substr(0, path.find('.')), baddot, okSymp, true);
        if (!VN_IS(genSymp->nodep(), GenBlock)) return false;
        if (isAboveSym(genSymp, defSymp)) return false;
        // Continue the upwards search above the scope containing the generate block
        return m_statep->findDotted(nodep->fileline(), genSymp->parentp()->parentp(), path, baddot,
                                    okSymp, true)
               != nullptr;
    }
    // Apply a defparam to parameter 'name' of the scope containing it
    void ownScopeDefParam(AstDefParam* nodep, const string& name) {
        // The parameter takes the value in every instance; instances' parameter value
        // assignments to it are dropped (IEEE 1800-2023 23.10)
        VSymEnt* const defSymp = m_statep->getNodeSym(nodep);
        const VSymEnt* const varSymp = defSymp->findIdFallback(name);
        AstVar* const varp = varSymp ? VN_CAST(varSymp->nodep(), Var) : nullptr;
        const string nameQ = AstNode::prettyNameQ(name);
        if (!varp) {
            nodep->v3error("In defparam, parameter " << nameQ << " never declared");
        } else if (!varp->isGParam()) {
            nodep->v3error("In defparam, "
                           << nameQ
                           << (varp->isParam() ? " is a local parameter (IEEE 1800-2023 6.20.4)"
                                               : " is not a parameter"));
        } else if (varSymp->parentp() != defSymp) {
            nodep->v3error("In defparam under generate block "
                           << defSymp->nodep()->prettyNameQ() << ", parameter " << nameQ
                           << " is outside that generate block (IEEE 1800-2023 23.10.1)");
        } else {
            // IEEE 1800-2023 23.10.1: Last defparam in source text wins
            if (varp->valuep()) pushDeletep(varp->valuep()->unlinkFrBack());
            varp->valuep(nodep->rhsp()->unlinkFrBack());
            m_statep->ownDefparamVarAdd(varp);
        }
    }
    // V3Param built the generate blocks, so check that the defparam's path, selecting generate
    // loop iterations, names an instance from each instance of its module (IEEE 1800-2023 23.6).
    // Through blocks sharing a name, V3Param also checks that the pin, maybe on a block not
    // built, gave the value.
    void checkDefParamPath(AstDefParam* nodep) {
        std::vector<VSymEnt*> instSyms;
        m_statep->takeDefParamScopes(nodep, instSyms);
        const AstVarXRef* const targetp = VN_AS(nodep->targetp(), VarXRef);
        const std::deque<string> names = VString::split(targetp->dotted(), '.');
        // A path from $root or a top module names the same instance from each, so is reported
        // once, as is one in the compilation unit
        const bool fromRoot = names.front() == "$root";
        std::vector<const VSymEnt*> missingSyms;
        for (VSymEnt* const instSymp : instSyms) {
            if (fromRoot) {
                VSymEnt* symp = m_statep->rootEntp();
                for (size_t i = 1; symp && i < names.size(); ++i) {
                    symp = symp->findIdFlat(names[i]);
                }
                if (!symp) missingSyms.push_back(nullptr);
                break;
            }
            // The first name upwards, as of an instance, generate block or top module, else as
            // the module name of an instance (IEEE 1800-2023 23.8); then each below the last
            // A loop found without the iteration selected stops the search
            const string loopName = names.front().substr(0, names.front().find("__BRA__"));
            VSymEnt* symp = instSymp;
            bool fromTop = false;
            for (; symp; symp = symp->parentp()) {
                VSymEnt* const childp = symp->findIdFlat(names.front());
                if (childp
                    && (VN_IS(childp->nodep(), Cell) || VN_IS(childp->nodep(), GenBlock)
                        || VN_IS(childp->nodep(), NodeModule))) {
                    fromTop = VN_IS(childp->nodep(), NodeModule);
                    symp = childp;
                    break;
                }
                if (loopName != names.front() && symp->findIdFlat(loopName)) {
                    symp = nullptr;
                    break;
                }
                const AstCell* const cellp = VN_CAST(symp->nodep(), Cell);
                if (cellp && cellp->modp()->origName() == names.front()) break;
            }
            for (size_t i = 1; symp && i < names.size(); ++i) symp = symp->findIdFlat(names[i]);
            if (!symp) missingSyms.push_back(fromTop ? nullptr : instanceSym(instSymp));
        }
        bool reported = false;
        for (const VSymEnt* const instSymp : missingSyms) {
            if (!instSymp) {
                if (!reported) {
                    nodep->v3error(
                        "In defparam, the path names no instance (IEEE 1800-2023 23.6)");
                }
                reported = true;
                continue;
            }
            string instPath;
            for (const VSymEnt* symp = instSymp; !VN_IS(symp->nodep(), Netlist);
                 symp = symp->parentp()) {
                const AstNodeModule* const modp = VN_CAST(symp->nodep(), NodeModule);
                instPath
                    = VString::dot(modp ? modp->origName() : symp->nodep()->name(), ".", instPath);
            }
            nodep->v3error("In defparam, the path names no instance from instance "
                           << AstNode::prettyNameQ(instPath) << " (IEEE 1800-2023 23.6)");
        }
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    // Whether a localparam's value is constp unchanged: with no type or range, or a 1-bit or
    // integer type the value fits, not yet known otherwise
    static bool fitsUnchanged(const AstVar* varp, const AstConst* constp) {
        const AstNodeDType* const dtypep = varp->childDTypep();
        if (!dtypep) return true;
        const AstBasicDType* const basicp = VN_CAST(dtypep, BasicDType);
        if (!basicp || basicp->rangep()) return false;
        const int width = constp->num().widthToFit();
        switch (basicp->keyword()) {
        case VBasicDTypeKwd::LOGIC_IMPLICIT: return true;
        case VBasicDTypeKwd::BIT:
        case VBasicDTypeKwd::LOGIC: return width <= 1;
        case VBasicDTypeKwd::INT:
        case VBasicDTypeKwd::INTEGER: return width <= 31;
        default: return false;
        }
    }
    // Return the value of a generate if condition, if a literal without X or Z bits, or a
    // localparam of such a value found from symp, so known before parameters are
    static const AstConst* literalCond(const AstNodeExpr* condp, VSymEnt* symp) {
        if (const AstConst* const constp = VN_CAST(condp, Const)) {
            return constp->num().isAnyXZ() ? nullptr : constp;
        }
        const AstParseRef* const refp = VN_CAST(condp, ParseRef);
        if (!refp) return nullptr;
        for (; symp; symp = symp->parentp()) {
            if (const VSymEnt* const foundp = symp->findIdFlatNoRef(refp->name())) {
                const AstVar* const varp = VN_CAST(foundp->nodep(), Var);
                if (!varp || varp->varType() != VVarType::LPARAM) return nullptr;
                const AstConst* const constp = VN_CAST(varp->valuep(), Const);
                if (!constp || constp->num().isAnyXZ() || !fitsUnchanged(varp, constp)) {
                    return nullptr;
                }
                return constp;
            }
        }
        return nullptr;
    }
    // Whether a generate block, with symbol symp, is built: yes if not in a loop, generate if or
    // case, or if in a generate if whose condition is known to build it; no if known not to;
    // else unknown, as parameters are not known yet
    enum class Built : uint8_t { YES, NO, UNKNOWN };
    static Built genBuilt(const AstGenBlock* blockp, VSymEnt* symp) {
        if (blockp->genforp()) return Built::UNKNOWN;
        const AstNode* const abovep = blockp->aboveLoopp();
        if (const AstGenIf* const ifp = VN_CAST(abovep, GenIf)) {
            const AstConst* const constp = literalCond(ifp->condp(), symp->parentp());
            if (!constp) return Built::UNKNOWN;
            bool inThen = false;
            for (const AstNode* np = ifp->thensp(); np; np = np->nextp()) inThen |= np == blockp;
            return constp->isZero() == inThen ? Built::NO : Built::YES;
        }
        return VN_IS(abovep, GenCaseItem) ? Built::UNKNOWN : Built::YES;
    }
    // Whether symp is in a generate block known not to be built
    static bool inUnbuilt(VSymEnt* symp) {
        for (; symp; symp = symp->parentp()) {
            const AstGenBlock* const blockp = VN_CAST(symp->nodep(), GenBlock);
            if (blockp && genBuilt(blockp, symp) == Built::NO) return true;
        }
        return false;
    }
    // Whether symp is in a generate block not also containing targetp, which may not be built
    static bool underGenBlock(VSymEnt* symp, const VSymEnt* targetp) {
        for (; symp; symp = symp->parentp()) {
            const AstGenBlock* const blockp = VN_CAST(symp->nodep(), GenBlock);
            if (!blockp || genBuilt(blockp, symp) == Built::YES) continue;
            const VSymEnt* abovep = targetp;
            while (abovep && abovep != symp) abovep = abovep->parentp();
            if (!abovep) return true;
        }
        return false;
    }
    // Whether V3Param gives an anchored defparam path's value to the instance of cellSymp, as
    // in ParamProcessor::defParamNames: the instances and generate blocks of the path are those
    // above it, directly under an instance of, or the top, module named by the anchor
    static bool anchoredNames(const string& anchoredPath, const VSymEnt* cellSymp) {
        std::deque<string> relNames = VString::split(anchoredPath, '.');
        const string anchor = relNames.front();
        relNames.pop_front();
        const VSymEnt* symp = cellSymp;
        for (auto it = relNames.crbegin(); it != relNames.crend(); ++it) {
            while (symp && !VN_IS(symp->nodep(), Cell) && !VN_IS(symp->nodep(), GenBlock)) {
                symp = symp->parentp();
            }
            if (!symp || symp->nodep()->name() != *it) return false;
            symp = symp->parentp();
        }
        // The next must be the instance or top, not a generate block
        for (; symp; symp = symp->parentp()) {
            if (VN_IS(symp->nodep(), GenBlock)) return false;
            if (const AstCell* const cellp = VN_CAST(symp->nodep(), Cell)) {
                return cellp->modp() && cellp->modp()->origName() == anchor;
            }
            if (const AstNodeModule* const modp = VN_CAST(symp->nodep(), NodeModule)) {
                return modp->origName() == anchor;
            }
        }
        return false;
    }
    // Whether the defparam's path, from its scopes in the instances of its module, may not name
    // foundp in exactly the instances of cellp V3Param gives the value to, as anchoredPath
    // names them: if it names another scope, or foundp in an instance not given the value,
    // from one; or names an instance given the value only from scopes in generate blocks,
    // which may not be built
    bool namesOtherInstances(AstDefParam* nodep, const string& lookupPath,
                             const string& anchoredPath, const VSymEnt* foundp,
                             const AstCell* cellp, const std::vector<VSymEnt*>& instScopes) {
        std::unordered_set<const VSymEnt*> given;  // Instances given the value
        for (const VSymEnt* const cellSymp : m_statep->cellInstSyms(cellp)) {
            if (inUnbuilt(cellSymp->parentp())) continue;
            if (anchoredNames(anchoredPath, cellSymp)) given.emplace(cellSymp);
        }
        std::unordered_set<const VSymEnt*> namedBuilt;  // Instances named from a built scope
        for (VSymEnt* const instSymp : instScopes) {
            if (inUnbuilt(instSymp)) continue;
            string baddot;
            VSymEnt* okSymp = nullptr;
            const VSymEnt* otherp = m_statep->findDotted(nodep->fileline(), instSymp, lookupPath,
                                                         baddot, okSymp, true);
            if (!otherp || otherp->nodep() != foundp->nodep()) return true;
            while (otherp && otherp->nodep() != cellp) otherp = otherp->parentp();
            if (!given.count(otherp)) return true;
            if (!underGenBlock(instSymp, otherp)) namedBuilt.emplace(otherp);
        }
        return namedBuilt.size() != given.size();
    }
    // Delete a defparam's pin, keeping the defparam for V3Param to check its value is constant
    void dropDefParamPin(DefParamPin& pinr) {
        VL_DO_DANGLING(pushDeletep(pinr.pinp->unlinkFrBack()), pinr.pinp);
        for (AstPin* const altPinp : pinr.altPinps) {
            VL_DO_DANGLING(pushDeletep(altPinp->unlinkFrBack()), altPinp);
        }
        AstDefParam* const checkp = pinr.ownValuep ? pinr.ownValuep : pinr.defParamp;
        if (checkp && VN_IS(checkp->rhsp(), NodeExpr)) {
            checkp->checkTarget(false);
            checkp->valueCheck(true);
        } else if (pinr.defParamp) {
            VL_DO_DANGLING(pushDeletep(pinr.defParamp->unlinkFrBack()), pinr.defParamp);
        }
        pinr = DefParamPin{};
    }
    void visit(AstDefParam* nodep) override {  // ParamVisitor::
        if (!m_statep->forPrimary()) {
            checkDefParamPath(nodep);
            return;
        }
        iterateChildren(nodep);
        const std::vector<VSymEnt*> instScopes = m_statep->takeDefParamInstScopes(nodep);
        AstParseRef* const targetp = VN_CAST(nodep->targetp(), ParseRef);
        UASSERT_OBJ(targetp, nodep, "verilog.y made defparam without parseref");
        const std::string name = targetp->name();
        nodep->v3warn(DEFPARAM, "defparam is deprecated (IEEE 1800-2023 C.4.1)\n"
                                    << nodep->warnMore()
                                    << "... Suggest use instantiation with '#(."
                                    << AstNode::prettyName(name) << "(...etc...))'");
        if (!nodep->pathp()) {
            ownScopeDefParam(nodep, name);
            VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
            return;
        }
        string lookupPath;
        const string path = defParamPath(nodep->pathp(), lookupPath);
        if (path.empty()) {
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        }
        string baddot;
        VSymEnt* okSymp = nullptr;
        VSymEnt* const defSymp = m_statep->getNodeSym(nodep);
        VSymEnt* const foundp
            = m_statep->findDotted(nodep->fileline(), defSymp, lookupPath, baddot, okSymp, true);
        const VSymEnt* indexSymp = foundp;
        if (foundp && !defParamIndicesOk(nodep->pathp(), indexSymp /*ref*/, defSymp)) {
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        }
        // A parameter in a named block, task or function (IEEE 1800-2023 23.10) is set
        // through the instance containing that scope; walk up one path component per scope.
        // Also walk generate blocks, to report that parameters under them are localparams.
        VSymEnt* cellSymp = foundp;
        string cellPath = path;
        while (cellSymp
               && (VN_IS(cellSymp->nodep(), NodeBlock) || VN_IS(cellSymp->nodep(), NodeFTask)
                   || VN_IS(cellSymp->nodep(), GenBlock))) {
            const size_t dotPos = cellPath.rfind('.');
            cellPath.erase(dotPos == string::npos ? 0 : dotPos);
            cellSymp = cellSymp->parentp();
        }
        AstCell* const cellp = cellSymp ? VN_CAST(cellSymp->nodep(), Cell) : nullptr;
        const VSymEnt* const varSymp = cellSymp != foundp ? foundp->findIdFlat(name) : nullptr;
        AstVar* const scopedVarp = varSymp ? VN_CAST(varSymp->nodep(), Var) : nullptr;
        const string varPathQ = AstNode::prettyNameQ(path + "." + name);
        // Before generate blocks are built, only one of blocks sharing a name is found, which
        // may not be the one built in the iteration selected
        bool sharedName = false;
        if (path != lookupPath) {
            const VSymEnt* symp = foundp;
            for (size_t n = VString::split(lookupPath, '.').size(); symp && n; --n) {
                sharedName = sharedName || m_statep->isGenAlt(symp);
                symp = symp->parentp();
            }
        }
        bool nonCellAlt = false;
        // A path selecting generate loop iterations is checked once they are built, see
        // sharedName
        const std::vector<AstCell*> altCellps
            = foundp && cellSymp == foundp && path == lookupPath
                  ? defParamAltCells(foundp, lookupPath, nonCellAlt /*ref*/)
                  : std::vector<AstCell*>{};
        if (sharedName
            && ((!cellp && !(cellSymp && VN_IS(cellSymp->nodep(), NodeModule)))
                || (cellSymp != foundp && !(scopedVarp && scopedVarp->isGParam())))) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: defparam with instance select through"
                                         " generate blocks of the same name");
        } else if (nonCellAlt) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: defparam of instance that another generate "
                                         "alternative declares as other than an instance: "
                                             << path);
        } else if (!cellp && !(cellSymp && VN_IS(cellSymp->nodep(), NodeModule))) {
            nodep->v3error("In defparam, instance " << path << " never declared");
        } else if (cellSymp != foundp && !varSymp) {
            nodep->v3error("In defparam, parameter " << varPathQ << " never declared");
        } else if (cellSymp != foundp && !(scopedVarp && scopedVarp->isGParam())) {
            // A parameter in a generate block, or in a module with a parameter port list, is a
            // localparam (IEEE 1800-2023 6.20.1, 6.20.4)
            nodep->v3error("In defparam, "
                           << varPathQ
                           << (scopedVarp && scopedVarp->isParam()
                                   ? " is a local parameter (IEEE 1800-2023 6.20.4)"
                                   : " is not a parameter"));
        } else if (!cellp || isAboveSym(cellSymp, defSymp)) {
            // The path names the instance containing the defparam, or one above it, e.g. by
            // its module name (IEEE 1800-2023 23.8); a top module has no instance
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: defparam to "
                              << varPathQ
                              << " in the instance containing the defparam or above it");
        } else if (nodep->fromBind() && instanceSym(defSymp)
                   && !isAboveSym(instanceSym(defSymp), cellSymp)) {
            // V3LinkCells found a bind's path from the module containing it; found upwards
            // from each instance it may name others (IEEE 1800-2023 23.8)
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: bind target path in a module, not below it.");
        } else if (VN_IS(defSymp->nodep(), GenBlock) && !isAboveSym(defSymp, cellSymp)) {
            // The defparam's symbol is its innermost generate block, else its module
            nodep->v3error("In defparam under generate block "
                           << defSymp->nodep()->prettyNameQ() << ", instance "
                           << AstNode::prettyNameQ(cellPath)
                           << " is outside that generate block (IEEE 1800-2023 23.10.1)");
        } else {
            const string anchoredPath = defParamAnchoredPath(nodep, cellPath);
            DefParamPins& pinsr
                = m_defParamPins[std::make_tuple(cellp, name, scopedVarp, anchoredPath)];
            DefParamPin& prevr = pinsr.last;
            if (prevr.pinp && prevr.cellSymp != cellSymp) {
                // The same instance through generate blocks of the same name, e.g. one in each
                // branch of a generate if, of which only one is elaborated
                nodep->v3warn(E_UNSUPPORTED, "Unsupported: defparam to the same parameter as a"
                                             " defparam in another generate block of the same"
                                             " name");
            } else {
                // If the instance is under the defparam's scope, V3Param passes the value down
                // from each instance of this module, so it uses the parameters of the module
                // declaring it (IEEE 1800-2023 23.10.1). Not if the path, e.g. from $root, only
                // comes back into the scope from above it, as it then names one instance.
                const std::deque<string> cellNames = VString::split(cellPath, '.');
                size_t belowDepth = 0;
                const VSymEnt* symp = cellSymp;
                for (; symp && symp != defSymp; symp = symp->parentp()) ++belowDepth;
                const bool below = symp && belowDepth + 1 >= cellNames.size();
                // A path selecting generate loop iterations, found from one instance of this
                // module, is checked from each once they are built (see checkDefParamPath)
                const bool checkTarget = !below && path != lookupPath;
                if (!below && !checkTarget && !VString::startsWith(lookupPath, "$root.")
                    && namesOtherInstances(nodep, lookupPath, anchoredPath, foundp, cellp,
                                           instScopes)) {
                    // Found upwards (IEEE 1800-2023 23.8) from its scope in each instance of
                    // its module, but V3Param gives the value to the one instance found from the
                    // last
                    nodep->v3warn(E_UNSUPPORTED, "Unsupported: defparam path "
                                                     << AstNode::prettyNameQ(path)
                                                     << " that may name different instances"
                                                        " from different instances of its"
                                                        " module");
                    VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                    return;
                }
                // IEEE 1800-2023 23.10.1: Last defparam in source text wins, also over a kept
                // defparam that would give V3Param its value. Two selecting generate loop
                // iterations from different scopes are both kept, for V3Param to check that
                // they agree. So are one of an instance under its scope, whose value V3Param
                // registers, and one of an instance not under its scope from another scope, for
                // V3Param to keep the one last in the source text. So is one later in the source
                // text than this one, as modules are not visited in source order.
                const bool bothSelect
                    = checkTarget && prevr.defParamp && prevr.defParamp->checkTarget();
                const bool prevBelow = prevr.defParamp && !prevr.defParamp->checkTarget();
                const bool oneBelow = below != prevBelow && prevr.defSymp != defSymp;
                // Only if it is the last in the source text of those visited, else dropping a
                // later one could leave it the value
                const bool prevLater
                    = prevr.pinp && prevr.keepLater && prevr.lastInSource
                      && prevr.pinp->fileline()->laterInSource(*nodep->fileline());
                if (prevr.pinp && !oneBelow && (!bothSelect || prevr.defSymp == defSymp)) {
                    if (prevLater) {
                        UASSERT_OBJ(!pinsr.kept.pinp, nodep, "Kept defparam pin not last");
                        pinsr.kept = prevr;
                    } else {
                        dropDefParamPin(prevr);
                    }
                }
                // Path to the instance from that scope: the last components of the path, which,
                // unlike symbols, have generate loop indices, and name an element of an arrayed
                // instance as V3Param does
                string belowPath;
                if (below) {
                    const VSymEnt* compSymp = cellSymp;
                    for (auto it = cellNames.cend(); it != cellNames.cend() - belowDepth;
                         compSymp = compSymp->parentp()) {
                        --it;
                        const AstCell* const compCellp = VN_CAST(compSymp->nodep(), Cell);
                        belowPath = VString::dot(
                            compCellp && compCellp->rangep() ? iterationPath(*it) : *it, ".",
                            belowPath);
                    }
                }
                // Path of a named block, task or function in the instance; in the pin's name,
                // so V3Param keys the value apart from a parameter of the same name elsewhere
                const string scopePath
                    = cellSymp != foundp ? path.substr(cellPath.size() + 1) : "";
                AstNode* const exprp = below ? nullptr : nodep->rhsp()->cloneTree(false);
                UINFO(9, "Defparam cell " << path << "." << name << " attach-to " << cellp
                                          << "  <= " << exprp);
                // Don't need to check the name of the defparam exists.  V3Param does.
                AstPin* const pinp = new AstPin{nodep->fileline(),
                                                -1,  // Pin# not relevant
                                                VString::dot(scopePath, ".", name), exprp};
                pinp->param(true);
                pinp->paramPath(anchoredPath);
                pinp->defparamGenAlt(defParamGenAlt(nodep, lookupPath));
                pinp->defparamSharedName(sharedName);
                pinp->defparamScope(
                    m_defParamScopeIds.emplace(defSymp, m_defParamScopeIds.size() + 1)
                        .first->second);
                pinp->modVarp(scopedVarp);
                cellp->addParamsp(pinp);
                // Only with a literal value, which is supported (see defParamModuleRefp), for
                // one instance, not selecting a generate loop iteration, and with the instance
                // and every instance of the defparam outside any generate block, so built;
                // V3Param would still give the value of one not built
                const auto outsideGenBlocks = [](const VSymEnt* symp) {
                    for (; symp; symp = symp->parentp()) {
                        if (VN_IS(symp->nodep(), GenBlock)) return false;
                    }
                    return true;
                };
                const bool keepLater
                    = VN_IS(exprp, Const) && altCellps.empty() && !checkTarget
                      && outsideGenBlocks(cellSymp) && !instScopes.empty()
                      && std::all_of(instScopes.begin(), instScopes.end(), outsideGenBlocks);
                // The last in the source text so far, in the file of the first: a pin kept as
                // later is superseded
                const bool lastInSource
                    = !pinsr.lastInSourcep
                      || nodep->fileline()->laterInSource(*pinsr.lastInSourcep);
                if (lastInSource) {
                    pinsr.lastInSourcep = nodep->fileline();
                    if (pinsr.kept.pinp) dropDefParamPin(pinsr.kept);
                }
                prevr = DefParamPin{pinp,
                                    cellSymp,
                                    exprp && !checkTarget ? nullptr : nodep,
                                    defSymp,
                                    exprp && !checkTarget ? nodep : nullptr,
                                    {},
                                    keepLater,
                                    lastInSource};
                for (AstCell* const altCellp : altCellps) {
                    AstPin* const altPinp = pinp->cloneTree(false);
                    altCellp->addParamsp(altPinp);
                    // For the value, see ResolveVisitor::visit(AstPin)
                    if (exprp) altPinp->user1p(defSymp);
                    prevr.altPinps.push_back(altPinp);
                }
                if (!exprp) {
                    pushDeletep(nodep->pathp()->unlinkFrBack());
                    targetp->replaceWith(new AstVarXRef{targetp->fileline(), name,
                                                        VString::dot(belowPath, ".", scopePath),
                                                        VAccess::WRITE});
                    VL_DO_DANGLING(pushDeletep(targetp), targetp);
                    return;
                }
                pinp->user1p(defSymp);  // For the value, see ResolveVisitor::visit(AstPin)
                if (checkTarget) {
                    nodep->checkTarget(true);
                    nodep->sharedName(sharedName);
                    pushDeletep(nodep->pathp()->unlinkFrBack());
                    targetp->replaceWith(new AstVarXRef{targetp->fileline(),
                                                        VString::dot(scopePath, ".", name),
                                                        iterationPath(cellPath), VAccess::WRITE});
                    VL_DO_DANGLING(pushDeletep(targetp), targetp);
                    return;
                }
                pushDeletep(nodep->pathp()->unlinkFrBack());
                targetp->replaceWith(
                    new AstVarXRef{targetp->fileline(), name, cellPath, VAccess::WRITE});
                VL_DO_DANGLING(pushDeletep(targetp), targetp);
                m_ownValueDefParams.push_back(nodep);
                return;
            }
        }
        VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
    }
    void visit(AstPort* nodep) override {  // ParamVisitor::
        // Port: Stash the pin number
        // Need to set pin numbers after varnames are created
        // But before we do the final resolution based on names
        VSymEnt* const foundp = m_statep->getNodeSym(m_modp)->findIdFlat(nodep->name());
        AstVar* const refp = foundp ? VN_CAST(foundp->nodep(), Var) : nullptr;
        if (!foundp) {
            nodep->v3error(
                "Input/output/inout declaration not found for port: " << nodep->prettyNameQ());
        } else if (!refp || (!refp->isIO() && !refp->isIfaceRef())) {
            nodep->v3error("Pin is not an in/out/inout/interface: " << nodep->prettyNameQ());
        } else {
            if (refp->user4()) {
                nodep->v3error("Duplicate declaration of port: "
                               << nodep->prettyNameQ() << '\n'
                               << nodep->warnContextPrimary() << '\n'
                               << refp->warnOther() << "... Location of original declaration\n"
                               << refp->warnContextSecondary());
            }
            refp->user4(true);
            VSymEnt* const symp = m_statep->insertSym(m_statep->getNodeSym(m_modp),
                                                      "__pinNumber" + cvtToStr(nodep->pinNum()),
                                                      refp, nullptr /*classOrPackagep*/);
            symp->exported(false);
            refp->pinNum(nodep->pinNum());
            // Put the variable where the port is, so that variables stay
            // in pin number sorted order. Otherwise hierarchical or JSON
            // may botch by-position instances.
            nodep->addHereThisAsNext(refp->unlinkFrBack());
        }
        // Ports not needed any more
        VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
    }
    void visit(AstAlias* nodep) override {  // ParamVisitor::
        // Undeclared alias operands are implicit nets (IEEE 1800-2023 10.11)
        pinImplicitExprRecurse(nodep->itemsp());
    }
    void visit(AstAssignW* nodep) override {  // ParamVisitor::
        // Deal with implicit definitions
        // We used to nodep->allowImplicit() here, but it turns out
        // normal "assigns" can also make implicit wires.  Yuk.
        pinImplicitExprRecurse(nodep->lhsp());
        iterateChildren(nodep);
    }

    void visit(AstImplicit* nodep) override {  // ParamVisitor::
        // Unsupported gates need implicit creation
        pinImplicitExprRecurse(nodep->exprsp());
        // We're done with implicit gates
        VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
    }
    void visit(AstClassOrPackageRef* nodep) override {  // ParamVisitor::
        if (auto* const fwdp = VN_CAST(nodep->classOrPackageNodep(), TypedefFwd)) {
            // Relink forward definitions to the "real" definition
            VSymEnt* const foundp = m_statep->getNodeSym(fwdp)->findIdFallback(fwdp->name());
            if (foundp && (VN_IS(foundp->nodep(), Class) || VN_IS(foundp->nodep(), Package))) {
                nodep->classOrPackagep(VN_AS(foundp->nodep(), NodeModule));
            } else if (foundp && VN_IS(foundp->nodep(), ParamTypeDType)) {
                UASSERT(m_statep->forPrimary(), "Param types should have been resolved");
                nodep->classOrPackageNodep(VN_AS(foundp->nodep(), ParamTypeDType));
            } else {
                if (foundp) UINFO(1, "found nodep = " << foundp->nodep());
                nodep->v3error(
                    "Forward typedef used as class/package does not resolve to class/package: "
                    << nodep->prettyNameQ() << '\n'
                    << nodep->warnContextPrimary() << '\n'
                    << (foundp ? nodep->warnMore() + "... Object with matching name\n"
                                     + foundp->nodep()->warnContextSecondary()
                               : ""));
            }
        }
        iterateChildren(nodep);
    }
    void visit(AstPull* nodep) override {  // ParamVisitor::
        // Deal with implicit definitions
        // We used to nodep->allowImplicit() here, but it turns out
        // normal "assigns" can also make implicit wires.  Yuk.
        pinImplicitExprRecurse(nodep->lhsp());
        iterateChildren(nodep);
    }
    void visit(AstTypedefFwd* nodep) override {  // ParamVisitor::
        VSymEnt* const foundp = m_statep->getNodeSym(nodep)->findIdFallback(nodep->name());
        if (foundp) {
            // If the typedef was earlier in source order (tokenNum), then remember that earlier
            // point to avoid error something wasn't declared
            // Might be forward declaring something odd (with declTokenNumSetMin not implemented,
            // but should be harmless to ignore as this is just for error detection
            AstNode* const defp = foundp->nodep();
            defp->declTokenNumSetMin(nodep->fileline()->tokenNum());
            // Check the kind of the definition, unless it is a typedef of another type name,
            // which is not resolved yet
            const AstTypedef* const typedefp = VN_CAST(defp, Typedef);
            if ((VN_IS(defp, Class) || (typedefp && !VN_IS(typedefp->subDTypep(), RefDType)))
                && !nodep->fwdType().isNodeCompatible(defp)) {
                nodep->v3error("Forward typedef " << nodep->prettyNameQ() << " declared as '"
                                                  << nodep->fwdType().ascii()
                                                  << "' does not match its definition"
                                                     " (IEEE 1800-2023 6.18)\n"
                                                  << nodep->warnContextPrimary() << '\n'
                                                  << defp->warnOther()
                                                  << "... Location of definition\n"
                                                  << defp->warnContextSecondary());
            }
        } else if (v3Global.opt.pedantic()) {
            // We only check it was ever really defined in pedantic mode, as it
            // might have been in a header file referring to a module we never
            // needed so there are false positives
            nodep->v3error(
                "Forward typedef unused or does not resolve to a data type (IEEE 1800-2023 6.18): "
                << nodep->prettyNameQ());
        }
        // We only needed the forward declaration in order to parse correctly.
        // Delete later as may be ClassOrPackageRef's still pointing to it
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }

    void visit(AstNode* nodep) override { iterateChildren(nodep); }  // ParamVisitor::

public:
    // CONSTRUCTORS
    LinkDotParamVisitor(AstNetlist* rootp, LinkDotState* statep)
        : m_statep{statep} {
        UINFO(4, __FUNCTION__ << ": ");
        iterate(rootp);
        // A defparam without a hierarchical path sets the parameter's value, not a pin, so
        // its place in the source text is not compared with those of the pins; keep only the
        // pin of the defparam visited last
        for (auto& pair : m_defParamPins) {
            DefParamPin& keptr = pair.second.kept;
            if (!keptr.pinp) continue;
            const AstCell* const cellp = std::get<0>(pair.first);
            const AstVar* varp = std::get<2>(pair.first);
            if (!varp && cellp->modp()) {
                const VSymEnt* const symp
                    = m_statep->getNodeSym(cellp->modp())->findIdFlat(std::get<1>(pair.first));
                varp = symp ? VN_CAST(symp->nodep(), Var) : nullptr;
            }
            if (!varp || m_statep->ownDefparamVar(varp)) dropDefParamPin(keptr);
        }
        for (AstDefParam* const nodep : m_ownValueDefParams) {
            if (!nodep->valueCheck()) VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
        }
    }
    ~LinkDotParamVisitor() override = default;
};

//======================================================================

class LinkDotScopeVisitor final : public VNVisitor {

    // STATE
    LinkDotState* const m_statep;  // State to pass between visitors, including symbol table
    const AstScope* m_scopep = nullptr;  // The current scope
    VSymEnt* m_modSymp = nullptr;  // Symbol entry for current module
    // Deferred AliasScope processing - must be done outer-to-inner for correct alias resolution
    std::vector<std::pair<AstAliasScope*, VSymEnt*>> m_deferredAliasScopes;
    std::vector<AstRtmdIfaceRef*> m_rtmdIfaceRefs;  // RtmdIfaceRefs to resolve at the end
    std::vector<AstScope*> m_scopesWithRtmdp;  // Scopes with a rtmdp() set
    std::vector<AstPin*> m_forceConnectionPinps;  // Shells to delete after all scopes consume them

    // METHODS
public:
    // getAlias with setVarAlias and setIfaceAlias implement disjoint-set data structure.
    // This algorithm is needed for the case when multiple alias statements
    // reference partially the same variables.
    static AstVarScope* getAlias(AstVarScope* const vscp) {
        if (vscp->user2p() && vscp != vscp->user2p()) {
            AstVarScope* const aliasp = getAlias(VN_AS(vscp->user2p(), VarScope));
            vscp->user2p(aliasp);
            return aliasp;
        } else {
            return vscp;
        }
    }

private:
    // Alias an interface reference to the interface it is connected to
    void setIfaceAlias(AstVarScope* const vscp, AstVarScope* const aliasp) {
        UASSERT_OBJ(vscp->varp()->isIfaceRef(), vscp, "Interface alias of non-interface");
        UASSERT_OBJ(aliasp->varp()->isIfaceRef(), aliasp, "Interface alias of non-interface");
        getAlias(vscp)->user2p(getAlias(aliasp));
    }

public:
    // Alias two variables. An output port in the lower scope survives, unless the other
    // must keep its own storage.
    static void setVarAlias(AstVarScope* ap, AstVarScope* bp) {
        UASSERT_OBJ(!ap->varp()->isIfaceRef(), ap, "Variable alias of interface");
        UASSERT_OBJ(!bp->varp()->isIfaceRef(), bp, "Variable alias of interface");
        ap = getAlias(ap);
        bp = getAlias(bp);
        if (ap == bp) return;
        AstVar* const aVarp = ap->varp();
        AstVar* const bVarp = bp->varp();
        // V3Const constified one side before aliasing, as it cannot know about strengths.
        // Undo that here, where both the alias and the strength assignment are known.
        if (aVarp->hasStrengthAssignment() || bVarp->hasStrengthAssignment()) {
            // Propagate, so later aliases of this set are covered
            for (AstVar* const varp : {aVarp, bVarp}) {
                varp->hasStrengthAssignment(true);
                varp->isConst(false);
                // A leftover value would still be propagated by V3Const
                if (AstNode* const valuep = varp->valuep()) valuep->unlinkFrBack()->deleteTree();
            }
        }
        const bool aWins = [&]() {
            // A primary IO is accessed directly by the user of the model, so must survive
            UASSERT_OBJ(!aVarp->isPrimaryIO() || !bVarp->isPrimaryIO(), ap,
                        "Alias of two primary IOs");
            if (bVarp->isPrimaryIO()) return false;
            if (aVarp->isPrimaryIO()) return true;
            // A forced or public variable must keep its own storage. If both are, either works.
            if (aVarp->isForced() != bVarp->isForced()) return aVarp->isForced();
            if (aVarp->isSigPublic() != bVarp->isSigPublic()) return aVarp->isSigPublic();
            // Otherwise prefer an output port in the lower scope. This enables better V3Combine
            // due to having fewer upward hierarchical references (which prevent combining).
            if (aVarp->direction() != VDirection::OUTPUT) return false;
            // Is 'ap' strictly below 'bp' in the hierarchy
            for (const AstScope* scopep = ap->scopep()->aboveScopep(); scopep;
                 scopep = scopep->aboveScopep()) {
                if (scopep == bp->scopep()) return true;
            }
            return false;
        }();
        if (aWins) {
            bp->user2p(ap);
        } else {
            ap->user2p(bp);
        }
    }

private:
    // VISITORS
    void visit(AstNetlist* nodep) override {  // ScopeVisitor::
        // Recurse..., backward as must do packages before using packages
        iterateChildrenBackwardsConst(nodep);
    }
    void visit(AstScope* nodep) override {  // ScopeVisitor::
        UINFO(8, "  SCOPE " << nodep);
        UASSERT_OBJ(m_statep->forScopeCreation(), nodep,
                    "Scopes should only exist right after V3Scope");
        // Using the CELL names, we created all hierarchy.  We now need to match this Scope
        // up with the hierarchy created by the CELL names.
        VL_RESTORER(m_modSymp);
        VL_RESTORER(m_scopep);
        m_modSymp = m_statep->getScopeSym(nodep);
        // Interfaces need another pass when signals are resolved. Register the scope's
        // entry, as that is the one holding the AstVarScopes.
        if (AstIface* const ifacep = VN_CAST(nodep->modp(), Iface)) {
            m_statep->insertIfaceModSym(ifacep, m_modSymp);
        }
        m_scopep = nodep;
        if (nodep->rtmdp()) m_scopesWithRtmdp.push_back(nodep);
        iterateChildren(nodep);
        if (AstCell* const cellp = nodep->aboveCellp()) {
            for (const AstPin* const pinp : cellp->pinspList()) {
                if (!pinp->unsupportedForceConnection()) continue;
                const AstVar* const formalp = pinp->modVarp();
                UASSERT_OBJ(!pinp->exprp() && formalp
                                && formalp->declDirection() == VDirection::INOUT,
                            pinp, "Expected an original INOUT pin shell");
                const VSymEnt* const symp = m_modSymp->findIdFlat(formalp->name());
                const AstVarScope* const vscp = symp ? VN_CAST(symp->nodep(), VarScope) : nullptr;
                UASSERT_OBJ(vscp && vscp->varp() == formalp && vscp->scopep() == nodep, pinp,
                            "INOUT pin shell not bound to its original scoped formal");
                m_statep->addForceConnectionError(vscp, pinp);
            }
        }
    }
    void visit(AstVarScope* nodep) override {  // ScopeVisitor::
        if (!nodep->varp()->isFuncLocal() && !nodep->varp()->isClassMember()) {
            VSymEnt* const varSymp
                = m_statep->insertSym(m_modSymp, nodep->varp()->name(), nodep, nullptr);
            // Also by the name instances below find it by, in its inlined scope
            if (nodep->varp()->isGlobalClockingEvent()) {
                const string& name = nodep->varp()->name();
                const string& origName = nodep->varp()->origName();
                UASSERT_OBJ(
                    name.size() >= origName.size()
                        && name.compare(name.size() - origName.size(), string::npos, origName)
                               == 0,
                    nodep, "Inlined name should end with the original name");
                m_modSymp->reinsert(name.substr(0, name.size() - origName.size())
                                        + AstClocking::globalEventName(),
                                    varSymp);
            }
            if (nodep->varp()->isIfaceRef()) {
                AstIfaceRefDType* const dtypep
                    = LinkDotState::ifaceRefFromArray(nodep->varp()->dtypep());
                UASSERT_OBJ(dtypep, nodep, "Non AstIfaceRefDType on isIfaceRef() var");
                if (nodep->varp()->isIfaceParent()) {
                    UINFO(9, "Iface parent ref var " << nodep->varp()->name() << " " << nodep);
                    // Find the interface cell the var references
                    UINFO(9, "Iface parent dtype " << dtypep);
                    const string ifcellname = dtypep->cellName();
                    string baddot;
                    VSymEnt* okSymp;
                    VSymEnt* cellSymp = m_statep->findDotted(nodep->fileline(), m_modSymp,
                                                             ifcellname, baddot, okSymp, false);
                    UASSERT_OBJ(
                        cellSymp, nodep,
                        "No symbol for interface instance: " << nodep->prettyNameQ(ifcellname));
                    UINFO(5, "       Found interface instance: se" << cvtToHex(cellSymp) << " "
                                                                   << cellSymp->nodep());
                    if (dtypep->modportName() != "") {
                        // Look up the modport within the interface cell's symbol table
                        VSymEnt* const mpSymp = cellSymp->findIdFallback(dtypep->modportName());
                        UASSERT_OBJ(mpSymp, nodep,
                                    "No symbol for interface modport: "
                                        << nodep->prettyNameQ(dtypep->modportName()));
                        cellSymp = mpSymp;
                        UINFO(5, "       Found modport cell: se" << cvtToHex(cellSymp) << " "
                                                                 << mpSymp->nodep());
                    }
                    // Interface reference; need to put whole thing into
                    // symtable, but can't clone it now as we may have a later
                    // alias for it.
                    m_statep->insertScopeAlias(LinkDotState::SAMN_IFTOP, varSymp, cellSymp);
                }
            }
        }
    }
    void visit(AstNodeFTask* nodep) override {  // ScopeVisitor::
        VSymEnt* const symp = m_statep->insertBlock(m_modSymp, nodep->name(), nodep, nullptr);
        symp->fallbackp(m_modSymp);
        iterateChildren(nodep);
    }
    void visit(AstForeach* nodep) override {  // ScopeVisitor::
        VSymEnt* const symp = m_statep->insertBlock(m_modSymp, nodep->name(), nodep, nullptr);
        symp->fallbackp(m_modSymp);
        // No recursion, we don't want to pick up variables
    }
    void visit(AstWith* nodep) override {  // ScopeVisitor::
        VSymEnt* const symp = m_statep->insertBlock(m_modSymp, nodep->name(), nodep, nullptr);
        symp->fallbackp(m_modSymp);
        iterateChildren(nodep);
    }
    void visit(AstAlias* nodep) override {  // ScopeVisitor::
        // Linked by LinkDotResolveVisitor, which can find any hierarchical reference
        m_statep->varAliases().emplace_back(nodep, m_modSymp);
    }
    void visit(AstRtmdIfaceRef* nodep) override {  // ScopeVisitor::
        // Defer until all alias scopes are resolved
        m_rtmdIfaceRefs.push_back(nodep);
    }
    void visit(AstAliasScope* nodep) override {  // ScopeVisitor::
        // Defer AliasScope processing - must process outer scopes before inner ones
        // so that nested interface port alias resolution works correctly
        UINFO(5, "ALIASSCOPE (deferred) " << nodep);
        m_deferredAliasScopes.emplace_back(nodep, m_modSymp);
    }
    void processAliasScope(AstAliasScope* nodep, VSymEnt* modSymp) {
        UINFO(5, "ALIASSCOPE  " << nodep);
        UINFOTREE(9, nodep, "", "avs");
        VSymEnt* rhsSymp;
        {
            AstVarRef* const refp = VN_CAST(nodep->rhsp(), VarRef);
            AstVarXRef* const xrefp = VN_CAST(nodep->rhsp(), VarXRef);
            UASSERT_OBJ(refp || xrefp, nodep,
                        "Unsupported: Non Var(X)Ref attached to interface pin");
            string inl
                = ((xrefp && xrefp->inlinedDots().size()) ? (xrefp->inlinedDots() + "__DOT__")
                                                          : "");
            const string dottedPath
                = (xrefp && !xrefp->dotted().empty()) ? (xrefp->dotted() + ".") : "";
            VSymEnt* symp = nullptr;
            string scopename;
            while (!symp) {
                scopename = refp ? refp->name()
                                 : (inl.size() ? (inl + dottedPath + xrefp->name())
                                               : (dottedPath + xrefp->name()));
                string baddot;
                VSymEnt* okSymp;
                symp = m_statep->findDotted(nodep->rhsp()->fileline(), modSymp, scopename, baddot,
                                            okSymp, true);
                if (inl == "") break;
                inl = LinkDotState::removeLastInlineScope(inl);
            }
            UASSERT_OBJ(symp, nodep, "No symbol for interface alias rhs");
            UINFO(5, "       Found a linked scope RHS: " << scopename << "  se" << cvtToHex(symp)
                                                         << " " << symp->nodep());
            rhsSymp = symp;
        }
        VSymEnt* lhsSymp;
        {
            const AstVarXRef* const xrefp = VN_CAST(nodep->lhsp(), VarXRef);
            const AstVarRef* const refp = VN_CAST(nodep->lhsp(), VarRef);

            UASSERT_OBJ(refp || xrefp, nodep,
                        "Unsupported: Non Var(X)Ref attached to interface pin");
            const string scopename
                = refp ? refp->varp()->name() : xrefp->dotted() + "." + xrefp->name();
            string baddot;
            VSymEnt* okSymp;
            VSymEnt* const symp = m_statep->findDotted(nodep->lhsp()->fileline(), modSymp,
                                                       scopename, baddot, okSymp, false);
            UASSERT_OBJ(symp, nodep, "No symbol for interface alias lhs");
            UINFO(5, "       Found a linked scope LHS: " << scopename << "  se" << cvtToHex(symp)
                                                         << " " << symp->nodep());
            lhsSymp = symp;
        }
        // Remember the alias - can't do it yet because we may have additional symbols to be added,
        // or maybe an alias of an alias
        m_statep->insertScopeAlias(LinkDotState::SAMN_IFTOP, lhsSymp, rhsSymp);
        AstVarScope* const lhsVscp = VN_CAST(lhsSymp->nodep(), VarScope);
        AstVarScope* const rhsVscp = VN_CAST(rhsSymp->nodep(), VarScope);
        UASSERT_OBJ(lhsVscp && rhsVscp, nodep, "Interface alias missing variable scope");
        setIfaceAlias(lhsVscp, rhsVscp);
        // We have stored the link, we don't need these any more
        VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
    }
    void processRtmdIfaceRefs() {
        // Link each descriptor interface reference to the inlined scope of the target interface
        for (AstRtmdIfaceRef* const nodep : m_rtmdIfaceRefs) {
            AstVarScope* const vscp = nodep->refp()->varScopep();
            const AstVarScope* const ifaceVscp = getAlias(vscp);
            // The scope of the interface instance, which is never the top, so has a descriptor
            AstRtmdHier* const levelp = ifaceVscp->scopep()->rtmdp();
            UASSERT_OBJ(levelp, nodep, "Interface reference target has no descriptor");
            nodep->ifaceRtmdp(levelp);
            // The reference is not needed any more
            pushDeletep(nodep->refp()->unlinkFrBack());
        }
        m_rtmdIfaceRefs.clear();
        // Scope to descriptor links are not needed any more
        for (AstScope* const scopep : m_scopesWithRtmdp) scopep->rtmdp(nullptr);
        m_scopesWithRtmdp.clear();
    }
    void processDeferredAliasScopes() {
        // Sort by hierarchy depth (shallower first) so outer aliases are resolved before inner
        // Pre-compute depth map to avoid O(N log N * D) complexity in sort comparisons
        std::unordered_map<VSymEnt*, int> depthMap;
        for (const auto& pair : m_deferredAliasScopes) {
            VSymEnt* const symp = pair.second;
            if (depthMap.find(symp) == depthMap.end()) {
                int depth = 0;
                for (VSymEnt* p = symp; p; p = p->parentp()) ++depth;
                depthMap[symp] = depth;
            }
        }
        std::stable_sort(m_deferredAliasScopes.begin(), m_deferredAliasScopes.end(),
                         [&depthMap](const std::pair<AstAliasScope*, VSymEnt*>& a,
                                     const std::pair<AstAliasScope*, VSymEnt*>& b) {
                             return depthMap.at(a.second) < depthMap.at(b.second);
                         });
        // Process in sorted order
        for (auto& pair : m_deferredAliasScopes) { processAliasScope(pair.first, pair.second); }
        m_deferredAliasScopes.clear();
    }
    void visit(AstNodeGen* nodep) override {  // ScopeVisitor::  // LCOV_EXCL_LINE
        nodep->v3fatalSrc("Generate constructs should have been reduced out");
    }
    // For speed, don't recurse things that can't have scope
    // Note we allow AstNodeStmt's as generates may be under them
    void visit(AstCell* nodep) override {  // ScopeVisitor::
        for (AstPin* const pinp : nodep->pinspList()) {
            if (pinp->unsupportedForceConnection()) m_forceConnectionPinps.push_back(pinp);
        }
    }
    void visit(AstVar*) override {}  // ScopeVisitor::
    void visit(AstNode* nodep) override { iterateChildren(nodep); }  // ScopeVisitor::

public:
    // CONSTRUCTORS
    LinkDotScopeVisitor(AstNetlist* rootp, LinkDotState* statep)
        : m_statep{statep} {
        UINFO(4, __FUNCTION__ << ": ");
        iterate(rootp);
        // A cell declaration can underlie more than one concrete scope.
        for (AstPin* const pinp : m_forceConnectionPinps) {
            VL_DO_DANGLING(pushDeletep(pinp->unlinkFrBack()), pinp);
        }
        // Process deferred AliasScopes in outer-to-inner order
        processDeferredAliasScopes();
        // Then the descriptor interface references that depend on them
        processRtmdIfaceRefs();
    }
    ~LinkDotScopeVisitor() override = default;
};

//======================================================================

// Iterate an interface to resolve modports
class LinkDotIfaceVisitor final : public VNVisitor {
    // STATE
    LinkDotState* const m_statep;  // State to pass between visitors, including symbol table
    VSymEnt* m_curSymp = nullptr;  // Symbol Entry for current table, where to lookup/insert
    // AstModportVarRefs to delete once all interface instances are processed
    std::vector<AstModportVarRef*> m_doneModportVarRefps;
    // Statements other than scopes of each interface iterated, see iterateIface
    std::unordered_map<const AstIface*, std::vector<AstNode*>> m_ifaceStmtps;
    VDouble0 m_statStmts;  // Interface statements and scopes iterated
    // Expression ports of the current modport by name, to report duplicates, as the symbols
    // of two ports naming one variable are the same
    std::unordered_map<std::string, const AstModportVarRef*> m_exprPortps;

    // VISITORS
    void visit(AstModport* nodep) override {  // IfaceVisitor::
        // Modport: Remember its name for later resolution
        UINFO(5, "   fiv: " << nodep);
        VL_RESTORER(m_curSymp);
        VL_RESTORER_CLEAR(m_exprPortps);
        {
            // Create symbol table for the vars
            m_curSymp = m_statep->insertBlock(m_curSymp, nodep->name(), nodep, nullptr);
            m_curSymp->fallbackp(VL_RESTORER_PREV(m_curSymp));
            iterateChildren(nodep);
        }
    }
    void visit(AstModportFTaskRef* nodep) override {  // IfaceVisitor::
        UINFO(5, "   fif: " << nodep);
        iterateChildren(nodep);
        VSymEnt* const symp = m_curSymp->findIdFallback(nodep->name());
        if (!symp) {
            nodep->v3error("Modport item not found: " << nodep->prettyNameQ());
        } else if (AstNodeFTask* const ftaskp = VN_CAST(symp->nodep(), NodeFTask)) {
            // Make symbol under modport that points at the _interface_'s var, not the modport.
            nodep->ftaskp(ftaskp);
            // The task keeps its own symbol, so its body names items of the interface, not
            // ports of the modport
            VSymEnt* const ftaskSymp = LinkDotState::getNodeSym(ftaskp);
            VSymEnt* const subSymp
                = m_statep->insertSym(m_curSymp, nodep->name(), ftaskp, nullptr /*package*/);
            ftaskp->user1p(ftaskSymp);
            m_statep->insertScopeAlias(LinkDotState::SAMN_MODPORT, subSymp, symp);
        } else {
            nodep->v3error("Modport item is not a function/task: " << nodep->prettyNameQ());
        }
        if (m_statep->forScopeCreation()) {
            // Done with AstModportFTaskRef.
            // Delete to prevent problems if we dead-delete pointed to ftask
            nodep->unlinkFrBack();
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
    }

    // Helper to resolve remaining path through a nested interface
    // When findDotted() partially matches (okSymp set, baddot non-empty),
    // this follows the interface type to resolve the remaining path.
    // Returns the resolved symbol, or nullptr if not found.
    // On success, clears baddot; on partial match of multi-level path, updates baddot.
    VSymEnt* resolveNestedInterfacePath(FileLine* fl, VSymEnt* okSymp, string& baddot) {
        if (!okSymp || baddot.empty()) return nullptr;

        static constexpr int MAX_NESTING_DEPTH = 64;
        VSymEnt* curOkSymp = okSymp;

        for (int depth = 0; depth < MAX_NESTING_DEPTH; ++depth) {
            // Try to get interface from the partially-matched symbol
            AstIface* ifacep = nullptr;
            if (const AstCell* const cellp = VN_CAST(curOkSymp->nodep(), Cell)) {
                ifacep = VN_CAST(cellp->modp(), Iface);
            } else if (const AstVar* const varp = VN_CAST(curOkSymp->nodep(), Var)) {
                if (varp->isIfaceRef()) {
                    if (const AstIfaceRefDType* const ifaceRefp
                        = LinkDotState::ifaceRefFromArray(varp->dtypep())) {
                        ifacep = ifaceRefp->ifaceViaCellp();
                    }
                }
            }

            if (!ifacep || !m_statep->existsNodeSym(ifacep)) return nullptr;

            VSymEnt* const ifaceSymp = m_statep->getNodeSym(ifacep);

            if (baddot.find('.') == string::npos) {
                // Simple identifier - direct lookup
                VSymEnt* const symp = ifaceSymp->findIdFallback(baddot);
                if (symp) baddot.clear();
                return symp;
            }

            // Multi-level path - use findDotted for partial resolution
            string remainingBaddot;
            VSymEnt* remainingOkSymp = nullptr;
            VSymEnt* const symp = m_statep->findDotted(fl, ifaceSymp, baddot, remainingBaddot,
                                                       remainingOkSymp, true);
            if (symp) {
                baddot = remainingBaddot;
                return symp;
            }

            // findDotted partially matched - check progress
            if (remainingBaddot == baddot || !remainingOkSymp) return nullptr;

            // Continue resolving with updated state
            baddot = remainingBaddot;
            curOkSymp = remainingOkSymp;
        }

        UINFO(1, "Nested interface resolution depth limit exceeded at " << fl);
        return nullptr;
    }

    // Whether a dotted path starts in the interface whose table is ifSymp: with one of its
    // items, or with the interface's own name (IEEE 1800-2023 23.8, 25.5.4)
    static bool startsInIface(VSymEnt* ifSymp, const string& dottedPath) {
        const string first = dottedPath.substr(0, dottedPath.find('.'));
        if (ifSymp->findIdFlat(first)) return true;
        const AstNodeModule* modp = VN_CAST(ifSymp->nodep(), NodeModule);
        if (const AstCell* const cellp = VN_CAST(ifSymp->nodep(), Cell)) modp = cellp->modp();
        return modp && modp->origName() == first;
    }
    // Resolve a modport expression to find the referenced symbol
    VSymEnt* resolveModportExpression(FileLine* fl, AstNodeExpr* exprp) {
        UINFO(5, "     resolveModportExpression: " << exprp);
        // An expression names items of the interface, not ports of the modport, which may have
        // the same names, nor items outside the interface (IEEE 1800-2023 25.5.4)
        VSymEnt* const ifSymp = m_curSymp->fallbackp();
        VSymEnt* symp = nullptr;
        if (AstParseRef* const refp = VN_CAST(exprp, ParseRef)) {
            // Simple variable reference: modport mp(input .a(sig_a))
            symp = ifSymp->findIdFallback(refp->name());
        } else if (AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
            // Already resolved VarRef (can happen if iterateChildren resolved it).
            // Look up by name, as during scope creation its varScopep() may be
            // that of another instance of the interface.
            symp = ifSymp->findIdFallback(refp->varp()->name());
        } else if (AstVarXRef* const refp = VN_CAST(exprp, VarXRef)) {
            // Resolved VarXRef (dotted reference resolved by earlier pass)
            if (refp->varp()) {
                // For nested interfaces, the var is in a different scope
                // First try to find the symbol via the var itself
                if (m_statep->existsNodeSym(refp->varp())) {
                    symp = m_statep->getNodeSym(refp->varp());
                } else {
                    // Fallback: look up in current scope
                    symp = m_curSymp->findIdFallback(refp->varp()->name());
                }
            } else if (!refp->dotted().empty()) {
                // varp not set yet - use dotted path to find the symbol
                // The dotted part (e.g., "base") is the interface cell, and name is the member
                const string fullPath = refp->dotted() + "." + refp->name();
                string baddot;
                VSymEnt* okSymp = nullptr;
                symp = m_statep->findDotted(fl, ifSymp, fullPath, baddot, okSymp, true);
                // Handle nested interface path when findDotted had partial match
                if (!symp) symp = resolveNestedInterfacePath(fl, okSymp, baddot);
            }
        } else if (AstDot* const dotp = VN_CAST(exprp, Dot)) {
            // Dotted path: modport mp(input .a(inner.sig))
            bool hasPartSelect = false;
            const string dottedPath = extractDottedPath(dotp, hasPartSelect);
            if (hasPartSelect) {
                fl->v3warn(
                    E_UNSUPPORTED,
                    "Unsupported: Modport expression with part select (IEEE 1800-2023 25.5.4)");
            } else {
                string baddot;
                VSymEnt* okSymp = nullptr;
                symp = m_statep->findDotted(fl, ifSymp, dottedPath, baddot, okSymp, true);

                // Handle nested interface path when findDotted had partial match
                if (okSymp && !baddot.empty()) {
                    VSymEnt* const resolvedp = resolveNestedInterfacePath(fl, okSymp, baddot);
                    if (resolvedp) symp = resolvedp;
                }

                if (symp && baddot.empty() && !startsInIface(ifSymp, dottedPath)) {
                    // A name outside the interface, e.g. of an instance beside it
                    fl->v3error("Modport expression target is not an item of the interface: "
                                << AstNode::prettyNameQ(dottedPath) << " (IEEE 1800-2023 25.5.4)");
                    symp = nullptr;
                } else if (!symp || !baddot.empty()) {
                    const AstVar* const varp = VN_CAST(okSymp->nodep(), Var);
                    // Typedefs are not yet resolved, so only a basic type is known to have no
                    // members
                    if (varp && !varp->isIfaceRef() && !VN_IS(varp->subDTypep(), BasicDType)) {
                        // Prefix is a variable, so the rest selects a struct/union member
                        fl->v3warn(E_UNSUPPORTED, "Unsupported: Modport expression with member "
                                                  "select (IEEE 1800-2023 25.5.4)");
                    } else {
                        fl->v3error("Can't find modport expression target: "
                                    << AstNode::prettyNameQ(dottedPath));
                    }
                    symp = nullptr;
                }
            }
        } else if (VN_IS(exprp, SelBit) || VN_IS(exprp, SelExtract)) {
            // Part select expressions not yet supported
            fl->v3warn(E_UNSUPPORTED,
                       "Unsupported: Modport expression with part select (IEEE 1800-2023 25.5.4)");
        } else {
            // Other expression types not supported
            fl->v3warn(E_UNSUPPORTED,
                       "Unsupported: Complex modport expression (IEEE 1800-2023 25.5.4)");
        }
        return symp;
    }

    void visit(AstModportVarRef* nodep) override {  // IfaceVisitor::
        UINFO(5, "   fiv: " << nodep);
        iterateChildren(nodep);
        VSymEnt* symp = nullptr;
        if (nodep->exprp()) {
            // Modport expression syntax: modport mp(input .port_name(expression))
            symp = resolveModportExpression(nodep->fileline(), nodep->exprp());
        } else {
            symp = m_curSymp->findIdFallback(nodep->name());
        }
        if (!symp) {
            nodep->v3error("Modport item not found: " << nodep->prettyNameQ());
        } else if (AstVar* const varp = VN_CAST(symp->nodep(), Var)) {
            // Make symbol under modport that points at the _interface_'s var via the modport.
            // (Need modport still to test input/output markings)
            nodep->varp(varp);
            if (nodep->exprp()) {
                const auto pair = m_exprPortps.emplace(nodep->name(), nodep);
                if (!pair.second) {
                    const AstModportVarRef* const origp = pair.first->second;
                    nodep->v3error("Duplicate declaration of modport port: "
                                   << nodep->prettyNameQ() << " (IEEE 1800-2023 25.5.4)\n"
                                   << nodep->warnContextPrimary() << '\n'
                                   << origp->warnOther()
                                   << "... Location of original declaration\n"
                                   << origp->warnContextSecondary());
                    return;
                }
                // For modport expressions, insert symbol pointing to the underlying var (not the
                // ModportVarRef which will be deleted during scope creation). The virtual port
                // name maps to the real signal's var.
                VSymEnt* const subSymp
                    = m_statep->insertSym(m_curSymp, nodep->name(), varp, nullptr /*package*/);
                m_statep->insertScopeAlias(LinkDotState::SAMN_MODPORT, subSymp, symp);
                if (nodep->direction().isReadOnly()) m_statep->readOnlyExprPort(subSymp);
            } else {
                // For regular modport items, insert symbol pointing to ModportVarRef for
                // input/output marking tests.
                m_statep->insertSym(m_curSymp, nodep->name(), nodep, nullptr /*package*/);
            }
        } else if (AstVarScope* const vscp = VN_CAST(symp->nodep(), VarScope)) {
            // Make symbol under modport that points at the _interface_'s var, not the modport.
            nodep->varp(vscp->varp());
            // Only insert symbol for modport expression virtual ports (exprp set).
            // For regular modport items, don't insert into the shared modport table because
            // each instance would overwrite the previous one, causing wrong VarScope lookups.
            // Regular items are found via the modport's fallback to the interface.
            if (nodep->exprp()) {
                VSymEnt* const subSymp
                    = m_statep->insertSym(m_curSymp, nodep->name(), vscp, nullptr /*package*/);
                m_statep->insertScopeAlias(LinkDotState::SAMN_MODPORT, subSymp, symp);
            }
        } else {
            nodep->v3error("Modport item is not a variable: " << nodep->prettyNameQ());
        }
        if (m_statep->forScopeCreation() && !nodep->user3SetOnce()) {
            // Done with AstModportVarRef, but each instance of the interface needs to resolve
            // modport expressions in its own scope, so delete it only after all instances.
            // Delete to prevent problems if we dead-delete pointed to variable
            m_doneModportVarRefps.push_back(nodep);
        }
    }
    void visit(AstModportClockingRef* nodep) override {  // IfaceVisitor::
        UINFO(5, "   fic: " << nodep);
        iterateChildren(nodep);
        VSymEnt* const symp = m_curSymp->findIdFallback(nodep->name());
        if (!symp) {
            nodep->v3error("Modport item not found: " << nodep->prettyNameQ());
        } else if (AstClocking* const clockingp = VN_CAST(symp->nodep(), Clocking)) {
            nodep->clockingp(clockingp);
            m_statep->insertSym(m_curSymp, nodep->name(), nodep, nullptr /*package*/);
        } else {
            nodep->v3error("Modport item is not a clocking block: " << nodep->prettyNameQ());
        }
    }
    void visit(AstScope* nodep) override {  // IfaceVisitor::
        if (nodep->user3SetOnce()) return;
        iterateChildren(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }  // IfaceVisitor::

public:
    // CONSTRUCTORS
    explicit LinkDotIfaceVisitor(LinkDotState* statep)
        : m_statep{statep} {
        UINFO(4, __FUNCTION__ << ": ");
    }
    ~LinkDotIfaceVisitor() override {
        V3Stats::addStatSum("LinkDot, interface statements iterated", m_statStmts);
        for (AstModportVarRef* nodep : m_doneModportVarRefps) {
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
        }
    }
    void iterateIface(AstIface* nodep, VSymEnt* curSymp) {
        m_curSymp = curSymp;
        // An interface module holds the scopes of all its instances, so iterating them for each
        // instance would take time quadratic in their number: they are iterated with the first
        // instance, and for the others only the statements that are not scopes
        const auto pair = m_ifaceStmtps.emplace(nodep, std::vector<AstNode*>{});
        if (pair.second) {
            for (AstNode* stmtp = nodep->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                ++m_statStmts;
                if (!VN_IS(stmtp, Scope)) pair.first->second.push_back(stmtp);
            }
            iterate(nodep);
        } else {
            m_statStmts += pair.first->second.size();
            for (AstNode* const stmtp : pair.first->second) iterate(stmtp);
        }
    }
};

void LinkDotState::computeIfaceModSyms() {
    //  AstScope::user3()  // bool. Already iterated by a LinkDotIfaceVisitor
    //  AstModportVarRef::user3()  // bool. Already queued for deletion
    const VNUser3InUse user3InUse;
    LinkDotIfaceVisitor visitor{this};
    for (const auto& itr : m_ifaceModSyms) visitor.iterateIface(itr.first, itr.second);
    m_ifaceModSyms.clear();
}

//======================================================================

class LinkDotResolveVisitor final : public VNVisitor {
    // NODE STATE
    // Cleared on global
    //  *::user1p()             -> See LinkDotState
    //  *::user2p()             -> See LinkDotState
    //  *::user3()              // bool. Processed
    //  *::user4()              -> See LinkDotState
    const VNUser3InUse m_inuser3;

    // TYPES
    enum DotPosition : uint8_t {
        // Must match ascii() method below
        DP_NONE = 0,  // Not under a DOT
        DP_PACKAGE,  // {package-or-class}:: DOT
        DP_FIRST,  // {scope-or-var} DOT
        DP_SCOPE,  // DOT... {scope-or-var} DOT
        DP_FINAL,  // [DOT...] {var-or-func-or-dtype} with no following dots
        DP_MEMBER  // DOT {member-name} [DOT...]
    };

    // STATE
    LinkDotState* const m_statep;  // State, including dotted symbol table
    VSymEnt* m_curSymp = nullptr;  // SymEnt for current lookup point
    VSymEnt* m_modSymp = nullptr;  // SymEnt for current module
    bool m_globalClockEventsMade = false;  // Made the event of each global clocking
    VSymEnt* m_pinSymp = nullptr;  // SymEnt for pin lookups
    VSymEnt* m_randSymp = nullptr;  // SymEnt for randomize target class's lookups
    const AstCell* m_cellp = nullptr;  // Current cell
    AstPin* m_pinp = nullptr;  // Current pin
    AstNodeModule* m_modp = nullptr;  // Current module
    AstGenBlock* m_genBlockp = nullptr;  // Current generate block
    AstNodeFTask* m_ftaskp = nullptr;  // Current function/task
    // Port and modport of the current out-of-block export body, see exportPortModport
    const LinkDotState::ExportBody* m_exportBodyp = nullptr;
    VSymEnt* m_argDefaultSymp = nullptr;  // Scope containing the subroutine of an argument
    const FileLine* m_declFlp = nullptr;  // Task, function or block declaration being resolved
    VSymEnt* m_declSymp = nullptr;  // SymEnt of the scope of the m_declFlp declaration
    AstNodeProcedure* m_procp = nullptr;  // Current process
    std::vector<AstNode*>
        m_unelabps;  // Tasks, functions and processes to remove, see unelaborated
    AstMethodCall* m_randMethodCallp = nullptr;  // Current randomize() method call
    // Per sequence and clock in the current module, the event fired at its end points, see
    // replaceSequenceMethod
    struct SequenceMethodVar final {
        // Context clock of the internal cover sequence, in the module; nullptr if its own
        const AstSenItem* clockp;
        AstVar* varp;  // Variable the method reads
    };
    // Variables of one sequence by a hash of the context clock, then by the clock
    using SequenceMethodVars = std::unordered_map<V3Hash, std::vector<SequenceMethodVar>>;
    std::map<const AstSequence*, SequenceMethodVars> m_seqTriggeredEvents;
    V3UniqueNames m_seqTriggeredNames{"__Vtriggered"};  // Names of those events
    // Per sequence and clock in the current module, the count of its end points, see
    // replaceSequenceMethod
    std::map<const AstSequence*, SequenceMethodVars> m_seqMatchedCounts;
    V3UniqueNames m_seqMatchedNames{"__Vmatched"};  // Names of those counts
    int m_modportNum = 0;  // Uniqueify modport numbers
    VDouble0 m_statSeqClockCompares;  // Statistic tracking context clock comparisons
    bool m_assertCtlModuleRelative = false;  // Normalized selector path starts at module scope
    std::vector<AstNodeModule*> m_assertCtlTops;  // Top scopes for implicit selection
    // Lexical children indexed by declaration identity for replay in another instance.
    std::unordered_map<const VSymEnt*, std::unordered_map<const AstNode*, VSymEnt*>>
        m_assertCtlChildren;
    // Interface pin bindings indexed once per instance declaration.
    std::unordered_map<const AstCell*, std::unordered_map<const AstVar*, const AstPin*>>
        m_assertCtlPins;
    // Concrete formal symbols mapped to the proven interface symbol, or nullptr if unproven.
    std::unordered_map<const VSymEnt*, VSymEnt*> m_assertCtlStaticIfaces;
    int m_indent = 0;  // Indentation (tree depth) for debug
    bool m_inSens = false;  // True if in senitem
    bool m_inGenBlock = false;  // True if in generate block
    std::unordered_set<const AstClass*> m_genClassps;  // Classes in generate blocks
    const AstWith* m_currentWithp = nullptr;  // Enclosing 'with' (nullptr if none)
    std::set<std::string>
        m_restrictedNamesUsed;  // Names from current 'with (id_list)' that resolved into target
    bool m_genericIfaceModule = false;  // True if in module containing generic interface
    std::map<std::string, AstNode*> m_ifClassImpNames;  // Names imported from interface class
    // Inherited interface implementations needing a forward in the current class, by name
    std::map<std::string, const VSymEnt*> m_ifForwards;
    // References to names imported through a wildcard package export
    struct WildcardExportRef final {
        // Not the reference itself, which may be deleted before the check
        FileLine* fileline;  // Reference location
        std::string name;  // Reference name
        const VSymEnt* foundp;  // Entry it found
        VSymEnt* lookupSymp;  // Scope it was looked up from
    };
    std::vector<WildcardExportRef> m_wildcardExportRefs;
    // Superclass symbols are completed independently of class bodies, which may nest
    // classes deriving from a class whose superclass is currently being resolved.
    std::set<const AstClass*> m_classInheritanceResolved;
    std::set<AstClass*> m_extendsParam;  // Classes that have a parameterized super class
                                         // (except the default instances)
                                         // They are added to the set only in linkDotPrimary.
    bool m_insideClassExtParam = false;  // Inside a class from m_extendsParam
    bool m_inClassHeader = false;  // Under a class's parameter ports or 'extends' list
    // Left side of a Dot starting a scope chain with a later parameterized class, e.g. 'pkg' in
    // 'pkg::cls#(1)::f()'
    const AstNode* m_paramedScopeLhsp = nullptr;
    std::vector<AstClass*> m_hidableClasses;  // Classes to checkHidableScopes, maybe repeated
    VDouble0 m_statHidableSteps;  // Statistic tracking classes searched by checkHidableScopes
    // Per class, the inherited class scope of each name inheritedScope has looked up
    std::unordered_map<const AstClass*, std::unordered_map<std::string, const VSymEnt*>>
        m_inheritedScopes;
    AstNew* m_explicitSuperNewp = nullptr;  // Hit a "super.new" call inside a "new" function
    // Pin used in this cell, by formal and defparam path (empty if not a defparam)
    std::map<std::pair<AstNode*, std::string>, AstPin*> m_usedPins;
    std::map<std::string, AstNodeModule*> m_modulesToRevisit;  // Modules to revisit a second time
    // Scoped: first parameter each upwards reference resolved to, by module and reference
    std::unordered_map<std::string, const AstVar*> m_upwardParams;
    // Scoped: first task/function each upwards call resolved to, by module and reference
    std::unordered_map<std::string, const AstNodeFTask*> m_upwardFTasks;
    AstNode* m_lastDeferredp = nullptr;  // Last node which requested a revisit of its module
    // Names of the ports of the modports of each interface, see modportPortName
    std::unordered_map<const AstIface*, std::unordered_set<std::string>> m_modportPortNames;
    AstNodeDType* m_packedArrayDtp = nullptr;  // Datatype reference for packed array
    bool m_inPackedArray = false;  // Currently traversing a packed array tree
    bool m_replaceWithAlias
        = true;  // Replace VarScope with an alias. Used in the handling of AstAlias
    bool m_inForceLhs = false;  // Resolving the target of a force or release
    bool m_isParam = false;  // Specifies whether currently visiting param variable
    bool m_resolvingTypedef = false;  // Currently traversing a Typedef tree

    struct DotStates final {
        DotPosition m_dotPos;  // Scope part of dotted resolution
        VSymEnt* m_dotSymp;  // SymEnt for dotted AstParse lookup
        AstVar* m_dotIfaceVarp;  // Interface port var for dotted modport lookup
        const AstDot* m_dotp;  // Current dot
        bool m_super;  // Starts with super reference
        bool m_unresolvedCell;  // Unresolved cell, needs help from V3Param
        bool m_unresolvedClass;  // Unresolved class reference, needs help from V3Param
        bool m_unresolvedGenericIface;  // Unresolved generic interface, needs help from V3Param
        bool m_unresolvedDeferred;  // Not found, resolve after V3Param, see visit(AstParseRef)
        bool m_dotConnModport;  // m_dotSymp is a modport only the instance connection names
        bool m_genBlk;  // Contains gen block reference
        bool m_genIfBlk;  // Contains generate if/case block reference, V3Param may prune
        AstNode* m_unlinkedScopep;  // Unresolved scope, needs corresponding VarXRef
        AstDisable* m_disablep;  // Disable statement under which the reference is
        bool m_dotErr;  // Error found in dotted resolution, ignore upwards
        string m_dotText;  // String of dotted names found in below parseref
        DotStates() { init(nullptr); }
        ~DotStates() = default;
        void init(VSymEnt* curSymp, bool unresolvedClass = false) {
            m_dotPos = DP_NONE;
            m_dotSymp = curSymp;
            m_dotIfaceVarp = nullptr;
            m_dotp = nullptr;
            m_super = false;
            m_dotErr = false;
            m_dotText = "";
            m_unresolvedCell = false;
            m_unresolvedClass = unresolvedClass;
            m_unresolvedGenericIface = false;
            m_unresolvedDeferred = false;
            m_dotConnModport = false;
            m_genBlk = false;
            m_genIfBlk = false;
            m_unlinkedScopep = nullptr;
            m_disablep = nullptr;
        }
        string ascii() const {
            static const char* const names[]
                = {"DP_NONE", "DP_PACKAGE", "DP_FIRST", "DP_SCOPE", "DP_FINAL", "DP_MEMBER"};
            std::ostringstream sstr;
            sstr << "ds=" << names[m_dotPos];
            sstr << "  dse" << cvtToHex(m_dotSymp);
            const string dsname = m_dotSymp->nodep()->name().substr(0, 8);
            sstr << "(" << m_dotSymp->nodep()->typeName() << (dsname.empty() ? "" : ":") << dsname
                 << ")";
            if (m_dotErr) sstr << "  [dotErr]";
            if (m_super) sstr << "  [super]";
            if (m_unresolvedCell) sstr << "  [unrCell]";
            if (m_unresolvedClass) sstr << "  [unrClass]";
            if (m_unresolvedGenericIface) sstr << "  [unrGIface]";
            if (m_genBlk) sstr << "  [genBlk]";
            if (m_genIfBlk) sstr << "  [genIfBlk]";
            sstr << "  txt=" << m_dotText;
            return sstr.str();
        }
    } m_ds;  // State to preserve across recursions
    LinkDotLexicalPaths m_lexicalPaths;  // Paths of disable targets

    // Whether a modport of the interface of interface port 'varp' has a port 'name', which the
    // port reaches if its connection names that modport (IEEE 1800-2023 25.5.4)
    bool modportPortName(const AstVar* varp, const string& name) {
        const AstIface* const ifacep
            = LinkDotState::ifaceRefFromArray(varp->subDTypep())->ifaceViaCellp();
        if (!m_modportPortNames.count(ifacep)) {
            std::unordered_set<std::string>& namesr = m_modportPortNames[ifacep];
            for (const AstNode* stmtp = ifacep->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                if (const AstModport* const modportp = VN_CAST(stmtp, Modport)) {
                    for (const AstNode* itemp = modportp->varsp(); itemp; itemp = itemp->nextp()) {
                        namesr.emplace(itemp->name());
                    }
                }
            }
        }
        return m_modportPortNames.at(ifacep).count(name);
    }

    // True if the lookup point is the current generate block itself
    bool inGenBlockScope() const {
        return m_genBlockp && m_curSymp == m_statep->getNodeSym(m_genBlockp);
    }

    static bool isBuiltinClassMethod(const string& name) {
        return name == "randomize" || name == "srandom" || name == "get_randstate"
               || name == "set_randstate" || name == "rand_mode" || name == "constraint_mode"
               || name == "pre_randomize" || name == "post_randomize";
    }

    // METHODS - Variables
    // Return the symbol a simple name in the declaration at m_declFlp refers to
    VSymEnt* findDeclaredBefore(VSymEnt* foundp, const string& name) const {
        // IEEE 1800-2023 6.18: a name declared later in the same task, function or block is not
        // yet visible, e.g. in the data type of an earlier port, so an outer declaration is used
        if (!foundp || !m_declFlp || m_declSymp->findIdFlat(name) != foundp) return foundp;
        // A forward typedef declares the name earlier than its typedef
        const AstNode* const foundNodep = foundp->nodep();
        const uint32_t foundTokenNum = foundNodep->declTokenNum()
                                           ? foundNodep->declTokenNum()
                                           : foundNodep->fileline()->tokenNum();
        if (foundTokenNum <= m_declFlp->tokenNum()) return foundp;
        VSymEnt* const outerp = m_declSymp->fallbackp()->findIdFallback(name);
        return outerp ? outerp : foundp;
    }
    // Set the declaration being resolved, at the given position
    void declarationAt(const FileLine* flp) {
        const bool local
            = VN_IS(m_curSymp->nodep(), NodeFTask) || VN_IS(m_curSymp->nodep(), NodeBlock);
        m_declFlp = local ? flp : nullptr;
        m_declSymp = m_curSymp;
    }
    VSymEnt* implicitScopeSymp(const AstParseRef* nodep) {
        // Innermost generate block, or the module, where the reference may be implicitly
        // declared, else nullptr
        for (VSymEnt* symp = m_curSymp; symp != m_modSymp; symp = symp->parentp()) {
            UASSERT_OBJ(symp, nodep, "Reference not under its module's symbol table");
            if (m_statep->implicitOk(symp->nodep(), nodep->name())) return symp;
        }
        return m_statep->implicitOk(m_modp, nodep->name()) ? m_modSymp : nullptr;
    }
    AstVar* createImplicitVar(VSymEnt* lookupSymp, AstParseRef* nodep, AstNodeModule* modp,
                              VSymEnt* moduleSymp, bool noWarn) {
        // Create implicit after warning
        if (!noWarn) {
            if (nodep->fileline()->warnIsOff(V3ErrorCode::I_DEF_NETTYPE_WIRE)) {
                const string suggest = m_statep->suggestSymFallback(moduleSymp, nodep->name(),
                                                                    LinkNodeMatcherVar{});
                nodep->v3error("Signal definition not found, and implicit disabled with "
                               "`default_nettype: "
                               << nodep->prettyNameQ() << '\n'
                               << (suggest.empty() ? "" : nodep->warnMore() + suggest));

            }
            // Bypass looking for suggestions if IMPLICIT is turned off
            // as there could be thousands of these suppressed in large netlists
            else if (!nodep->fileline()->warnIsOff(V3ErrorCode::IMPLICIT)) {
                const string suggest = m_statep->suggestSymFallback(moduleSymp, nodep->name(),
                                                                    LinkNodeMatcherVar{});
                nodep->v3warn(IMPLICIT,
                              "Signal definition not found, creating implicitly: "
                                  << nodep->prettyNameQ() << '\n'
                                  << (suggest.empty() ? "" : nodep->warnMore() + suggest));
            }
        }
        AstVar* const newp
            = new AstVar{nodep->fileline(), VVarType::WIRE, nodep->name(), VFlagLogicPacked{}, 1};
        newp->lifetime(VLifetime::STATIC_IMPLICIT);
        newp->trace(modp->modTrace());
        // Declare in the module or generate block lookupSymp, which might be above the
        // current scope (IEEE 1800-2023 6.10)
        if (AstGenBlock* const blockp = VN_CAST(lookupSymp->nodep(), GenBlock)) {
            if (AstGenFor* const forp = blockp->genforp()) {
                forp->addItemsp(newp);  // In each iteration
            } else {
                blockp->addItemsp(newp);
            }
        } else {
            modp->addStmtsp(newp);
        }
        m_statep->insertSym(lookupSymp, newp->name(), newp, nullptr /*classOrPackagep*/);
        return newp;
    }
    // Whether a write through input port symp of a modport only the instance connection names
    // warns, as other simulators take the port as one without the modport: unless a modport
    // expression port names another item, which is not the item of the port's name
    static bool connModportWarns(const VSymEnt* symp, const AstNode* nodep) {
        const AstVar* const varp = VN_CAST(symp->nodep(), Var);
        return !varp || varp->name() == nodep->name();
    }
    AstVar* foundToVarp(const VSymEnt* symp, AstNode* nodep, bool connModport = false) {
        // Return a variable if possible, auto converting a modport to variable
        if (!symp) return nullptr;
        const AstModportVarRef* const snodep = VN_CAST(symp->nodep(), ModportVarRef);
        AstVar* const varp = snodep ? snodep->varp() : VN_CAST(symp->nodep(), Var);
        if (!varp || !m_statep->readOnlyModportSym(symp)) return varp;
        // A write through an input port is reported by V3LinkLValue, which tells a write of a
        // member of an object from one of its handle (IEEE 1800-2023 6.20.6)
        if (AstVarXRef* const xrefp = VN_CAST(nodep, VarXRef)) {
            if (m_statep->forParamed()) {
                xrefp->readOnlyModport(true);
                xrefp->connModport(connModport && connModportWarns(symp, nodep));
            }
        }
        return varp;
    }
    // Likewise a task or function called through an interface port whose symbol is dotSymp
    VSymEnt* connModportUnlistedFTask(AstNodeFTaskRef* nodep, VSymEnt* dotSymp) {
        const AstVar* const varp = VN_CAST(dotSymp->nodep(), Var);
        const AstIfaceRefDType* const ifaceRefp
            = varp ? LinkDotState::ifaceRefFromArray(varp->subDTypep()) : nullptr;
        if (!ifaceRefp || !ifaceRefp->connModport() || !ifaceRefp->modportp()
            || !m_statep->existsNodeSym(ifaceRefp->modportp())) {
            return nullptr;
        }
        return connModportUnlisted(nodep, m_statep->getNodeSym(ifaceRefp->modportp()));
    }
    // The item of the interface of modport symbol modportSymp, which the modport does not list,
    // reached as by other simulators through a port whose modport only the instance connection
    // names, else nullptr. Parameters are found through any modport.
    VSymEnt* connModportUnlisted(AstNode* nodep, VSymEnt* modportSymp) {
        if (!VN_IS(modportSymp->nodep(), Modport) || !modportSymp->fallbackp()) return nullptr;
        VSymEnt* const foundp = modportSymp->fallbackp()->findIdFlat(nodep->name());
        if (!foundp) return nullptr;
        if (const AstVar* const varp = VN_CAST(foundp->nodep(), Var)) {
            if (varp->isParam()) return nullptr;
        } else if (VN_IS(foundp->nodep(), GenBlock) || VN_IS(foundp->nodep(), Clocking)) {
            return foundp;  // Reported where the path of the reference is found, see findDotted
        } else if (!VN_IS(foundp->nodep(), NodeFTask)) {
            return nullptr;
        }
        nodep->v3warn(NONSTD, "Non-standard reference to " << nodep->prettyNameQ()
                                                           << " through modport "
                                                           << modportSymp->nodep()->prettyNameQ()
                                                           << ", named by the instance connection"
                                                              ", which does not list it");
        return foundp;
    }

    // Look up a virtual port through modport expression mapping.
    // When a dotted reference uses a modport with expression syntax, the virtual port name
    // maps to the real signal. This helper resolves that mapping during scope creation.
    // Returns the VarScope for the real signal, or nullptr if not found.
    AstVarScope* findVirtualPortVarScope(VSymEnt* dotSymp, const string& portName) {
        const AstVarScope* const dotVscp = VN_CAST(dotSymp->nodep(), VarScope);
        const AstVar* const dotVarp = dotVscp ? dotVscp->varp() : nullptr;
        if (!dotVarp) return nullptr;

        AstNodeDType* dtypep = dotVarp->childDTypep();
        if (!dtypep) dtypep = dotVarp->subDTypep();
        if (!dtypep) return nullptr;
        const AstIfaceRefDType* const ifaceRefp = VN_CAST(dtypep, IfaceRefDType);
        if (!ifaceRefp || !ifaceRefp->modportp()) return nullptr;

        // The interface port has the symbols of the connected interface cell imported.
        // (The dtype's ifaceViaCellp() is not necessarily the connected cell, as several
        // instances may share the dtype.)
        VSymEnt* const ifaceCellSymp = dotSymp;

        // Look up modport by name in interface cell
        VSymEnt* const modportSymp = ifaceCellSymp->findIdFallback(ifaceRefp->modportp()->name());
        if (!modportSymp) return nullptr;

        // Look up virtual port name in modport symbol table, not in its fallback interface
        VSymEnt* const virtPortp = modportSymp->findIdFlat(portName);
        if (!virtPortp) return nullptr;

        // Symbol may point to VarScope or Var
        if (AstVarScope* vscp = VN_CAST(virtPortp->nodep(), VarScope)) return vscp;

        // Symbol points to Var - look up VarScope by name in interface cell
        if (const AstVar* const realVarp = VN_CAST(virtPortp->nodep(), Var)) {
            string baddot;
            VSymEnt* const realFoundp
                = m_statep->findSymPrefixed(ifaceCellSymp, realVarp->name(), baddot, true, true);
            return realFoundp ? VN_CAST(realFoundp->nodep(), VarScope) : nullptr;
        }
        return nullptr;
    }

    // For class 'classp' as the last name of a path through an interface instance or port, a type
    // (IEEE 1800-2023 6.18), a typedef of it in the interface, so the reference is linked as one
    // to a typedef is, to the interface's specialization. Else nullptr.
    AstTypedef* ifaceClassTypedef(AstClass* classp) {
        const AstCell* const cellp = m_ds.m_dotPos == DP_FINAL && m_ds.m_dotSymp
                                         ? VN_CAST(m_ds.m_dotSymp->nodep(), Cell)
                                         : nullptr;
        AstIface* const ifacep = cellp ? VN_CAST(cellp->modp(), Iface) : nullptr;
        if (!ifacep) return nullptr;
        const string name = "__VclassType_" + classp->name();
        VSymEnt* const ifaceSymp = m_statep->getNodeSym(ifacep);
        if (const VSymEnt* const foundp = ifaceSymp->findIdFlat(name)) {
            return VN_AS(foundp->nodep(), Typedef);
        }
        FileLine* const flp = classp->fileline();
        AstTypedef* const defp = new AstTypedef{flp, name, nullptr, VFlagChildDType{},
                                                new AstClassRefDType{flp, classp, nullptr}};
        ifacep->addStmtsp(defp);
        m_statep->insertSym(ifaceSymp, name, defp, nullptr);
        return defp;
    }

    // Capture a ParamTypeDType reference for interface typedef retargeting.
    // Called when a RefDType resolves to a ParamTypeDType owned by an interface.
    void captureIfaceParamType(AstRefDType* nodep, AstParamTypeDType* defp) {
        if (!V3LinkDotIfaceCapture::enabled() || !m_statep->forPrimary()) return;
        AstNodeModule* const defOwnerModp = V3LinkDotIfaceCapture::findOwnerModule(defp);
        if (!defOwnerModp || !VN_IS(defOwnerModp, Iface)) return;
        AstCell* const cellForCapturep
            = m_ds.m_dotSymp ? VN_CAST(m_ds.m_dotSymp->nodep(), Cell) : nullptr;
        if (!cellForCapturep) return;
        UINFO(9, indent() << "iface capture add paramtype " << nodep
                          << " iface=" << defOwnerModp->prettyNameQ());
        V3LinkDotIfaceCapture::addParamType(nodep, cellForCapturep->name(), m_modp, defp,
                                            defOwnerModp->name());
    }

    AstNodeStmt* addImplicitSuperNewCall(AstFunc* const nodep,
                                         const AstClassExtends* const classExtendsp) {
        // Returns the added node
        FileLine* const fl = nodep->fileline();
        AstArg* argsp = nullptr;
        if (classExtendsp->argsp()) argsp = classExtendsp->argsp()->cloneTree(true);
        AstNew* const newExprp = new AstNew{fl, argsp};
        newExprp->isImplicit(true);
        AstDot* const superNewp = new AstDot{fl, false, AstParseRef::newSuper(fl), newExprp};
        AstNodeStmt* const superNewStmtp = superNewp->makeStmt();
        // super.new shall be the first statement (IEEE 1800-2023 8.15)
        nodep->prependStmtsp(superNewStmtp);
        return superNewStmtp;
    }
    void checkNoDot(AstNode* nodep) {
        if (VL_UNLIKELY(!nodep)) {
            UINFO(9, indent() << "iface capture null node passed to checkNoDot; dot state="
                              << m_ds.ascii());
            m_ds.m_dotErr = true;
            return;
        }
        if (VL_UNLIKELY(m_ds.m_dotPos != DP_NONE)) {
            UINFO(9, indent() << "ds=" << m_ds.ascii());
            UINFO(9, indent() << "iface capture checkNoDot hit node=" << nodep
                              << " dotState=" << m_ds.ascii());
            if (VL_UNLIKELY(!m_ds.m_dotp)) {
                nodep->v3error("Syntax error: Not expecting " << nodep->type()
                                                              << " here (missing dot context)");
            } else {
                nodep->v3error("Syntax error: Not expecting "
                               << nodep->type() << " under a " << nodep->backp()->type()
                               << " in dotted expression\n"
                               << nodep->warnContextPrimary() << m_ds.m_dotp->warnOther()
                               << "... Resolving this reference\n"
                               << m_ds.m_dotp->warnContextSecondary());
            }
            m_ds.m_dotErr = true;
        }
    }
    AstVar* findIfaceTopVarp(AstNode* nodep, VSymEnt* parentEntp, const string& name) {
        const string findName = name + "__Viftop";
        VSymEnt* const ifaceSymp = parentEntp->findIdFallback(findName);
        AstVar* const ifaceTopVarp = ifaceSymp ? VN_AS(ifaceSymp->nodep(), Var) : nullptr;
        UASSERT_OBJ(ifaceTopVarp, nodep, "Can't find interface var ref: " << findName);
        return ifaceTopVarp;
    }
    AstVar* resolveModportIfaceVarp(AstParseRef* nodep) {
        if (m_ds.m_dotIfaceVarp) return m_ds.m_dotIfaceVarp;
        if (AstCell* const cellp = VN_CAST(m_ds.m_dotSymp->nodep(), Cell)) {
            UASSERT_OBJ(VN_IS(cellp->modp(), Iface), nodep,
                        "Modport not referenced from underneath an interface");
            VSymEnt* const cellEntp = m_statep->getNodeSym(cellp);
            UASSERT_OBJ(cellEntp, nodep, "No interface sym entry");
            // Drop __BRA__??__KET__ as cells lack that naming yet
            return findIfaceTopVarp(nodep, cellEntp->parentp(), cellp->name());
        }
        return nullptr;
    }
    AstVarXRef* newIfaceXRef(FileLine* fl, AstVar* varp, const string& dotted) {
        AstVarXRef* const refp = new AstVarXRef{fl, varp, dotted, VAccess::READ};
        // Relinked once V3Param has elaborated the generate blocks
        refp->containsGenBlock(m_ds.m_genBlk);
        return refp;
    }
    AstRSProd* findProd(AstNode* nodep, VSymEnt* parentEntp, const string& name) {
        const VSymEnt* const foundp = parentEntp->findIdFallback(name);
        AstRSProd* foundNodep = foundp ? VN_CAST(foundp->nodep(), RSProd) : nullptr;
        if (!foundNodep) {
            VSpellCheck speller;
            LinkNodeMatcherProd matcher;
            parentEntp->candidateIdFlat(&speller, &matcher, false);
            const string suggest = speller.bestCandidateMsg(name);
            UINFO(1, "   ErrParseRef curSymp=se" << cvtToHex(parentEntp));
            nodep->v3error("Production " << AstNode::prettyNameQ(name) << " not found\n"
                                         << (suggest.empty() ? "" : nodep->warnMore() + suggest));
            return nullptr;
        }
        return foundNodep;
    }
    void duplicatePinError(AstPin* nodep, AstNode* origp, const char* whatp) {
        nodep->v3error("Duplicate " << whatp << " connection: " << nodep->prettyNameQ() << '\n'
                                    << nodep->warnContextPrimary() << '\n'
                                    << origp->warnOther() << "... Location of original " << whatp
                                    << " connection\n"
                                    << origp->warnContextSecondary());
    }
    void markAndCheckPinDup(AstPin* nodep, AstNode* refp, const char* whatp) {
        // A defparam overrides an instance's parameter value assignment (IEEE 1800-2023
        // 23.10), and V3Param checks defparams of one parameter agree
        if (!nodep->paramPath().empty()) return;
        const auto pair = m_usedPins.emplace(std::make_pair(refp, nodep->paramPath()), nodep);
        if (!pair.second) duplicatePinError(nodep, pair.first->second, whatp);
    }
    static bool extendsClass(const AstClass* classp, const AstClass* targetp) {
        // Return true if classp inherits from targetp through already resolved extends
        // If performance of this becomes a problem, use just a counter to check
        // exceeds some number of iterations then perform the more expensive analysis
        std::set<const AstClass*> visited;
        std::vector<const AstClass*> todo{classp};
        while (!todo.empty()) {
            const AstClass* const currp = todo.back();
            todo.pop_back();
            if (currp == targetp) return true;
            if (!visited.insert(currp).second) continue;
            for (const AstClassExtends* const cextp : currp->extendspList()) {
                if (const AstClass* const basep = cextp->classOrNullp()) todo.push_back(basep);
            }
        }
        return false;
    }
    static AstClocking* sensClockingp(AstNode* nodep) {
        // Return the clocking block referenced by nodep, either directly or through a modport
        if (AstClocking* const clockingp = VN_CAST(nodep, Clocking)) return clockingp;
        if (const AstModportClockingRef* const clockingRefp = VN_CAST(nodep, ModportClockingRef))
            return clockingRefp->clockingp();
        return nullptr;
    }
    static constexpr const char* globalClockMissingMessage
        = "No global clocking in the instance, or in an enclosing instance, for '$global_clock'"
          " (IEEE 1800-2023 14.14).";
    // A reference to the global clocking of an enclosing instance, see visit(AstParseRef)
    static bool isGlobalClockXRef(const AstVarXRef* nodep) {
        return nodep->dotted().empty() && nodep->name() == AstClocking::globalEventName();
    }
    // The event of the global clocking effective at a scope: the nearest one declared in it or
    // an enclosing instance (IEEE 1800-2023 14.14)
    VSymEnt* findGlobalClockEventSymp(VSymEnt* symp, string& baddot) {
        const string name = AstClocking::globalEventName();
        for (; symp; symp = symp->parentp()) {
            if (VSymEnt* const foundp
                = m_statep->findSymPrefixed(symp, name, baddot, false, false)) {
                return foundp;
            }
        }
        return nullptr;
    }
    VSymEnt* getCreateClockingEventSymEnt(AstClocking* clockingp) {
        AstVar* const eventp = clockingp->ensureEventp(true);
        if (!eventp->user1p()) eventp->user1p(new VSymEnt{m_statep->symsp(), eventp});
        return reinterpret_cast<VSymEnt*>(eventp->user1p());
    }
    // Whether a hierarchical reference not found is resolved after V3Param instead of reported,
    // as in a generate block, which is not elaborated unless built (IEEE 1800-2023 27.4, 27.5).
    // Not in an interface that is not elaborated at all, see unelaborated.
    bool resolveAfterParam() const {
        return m_statep->forPrimary() && m_inGenBlock && !m_statep->vifOnly(m_modp);
    }
    VSymEnt* findInlinedDotsSym(AstNode* nodep, const string& inlinedDots) {
        // Return scope that applies for searching, given renaming due to module inlining.
        // Dotted lookup is always relative to module, as maybe variable
        // name lower down with same scope name we want to ignore (t_math_divw)
        VSymEnt* dotSymp = m_modSymp;
        // References in a class are relative to the module the class is declared in
        while (VN_IS(dotSymp->nodep(), Class)) dotSymp = dotSymp->parentp();
        const string inl = AstNode::dedotName(inlinedDots);
        string baddot;
        VSymEnt* okSymp = nullptr;
        dotSymp = m_statep->findDotted(nodep->fileline(), dotSymp, inl, baddot, okSymp, false);
        UASSERT_OBJ(dotSymp, nodep,
                    "Couldn't resolve inlined scope " << AstNode::prettyNameQ(baddot)
                                                      << " in: " << inlinedDots);
        UINFO(9, indent() << "findInlinedDotsSym " << dotSymp
                          << " search start due to inlinedDots=" << inlinedDots);
        return dotSymp;
    }
    // Whether a dotted path names, from within, the blocks or subroutines enclosing the
    // reference at refSymp down to dotSymp, which so are of the current activation, not another
    // instance's
    static bool isEnclosingPath(const VSymEnt* dotSymp, const VSymEnt* refSymp,
                                const string& dotted) {
        const VSymEnt* abovep = refSymp;
        while (abovep && abovep != dotSymp) abovep = abovep->parentp();
        if (!abovep) return false;
        // The names from dotSymp upwards are the path's, last first
        const VSymEnt* symp = dotSymp;
        string::size_type end = dotted.size();
        while (true) {
            if (!symp || VN_IS(symp->nodep(), Cell) || VN_IS(symp->nodep(), NodeModule)) {
                return false;
            }
            const string::size_type pos = dotted.rfind('.', end ? end - 1 : 0);
            const string::size_type begin = pos == string::npos || pos >= end ? 0 : pos + 1;
            if (symp->nodep()->name() != dotted.substr(begin, end - begin)) return false;
            if (begin == 0) return true;
            end = begin - 1;
            symp = symp->parentp();
        }
    }
    bool outsideModule(const VSymEnt* symp) const {
        // Whether a symbol found is not of the current module, nor of its blocks
        for (symp = symp->parentp(); symp; symp = symp->parentp()) {
            if (symp == m_modSymp) return false;
            if (!VN_IS(symp->nodep(), NodeBlock) && !VN_IS(symp->nodep(), GenBlock)) return true;
        }
        return true;
    }
    string resolvedScopePath(const VSymEnt* symp) const {
        // Use the resolved symbol's ancestry, independent of the reference's spelling.
        // Descendants are module-relative; upward references retain their rooted path.
        std::vector<string> scopes;
        for (; symp != m_modSymp && symp->parentp(); symp = symp->parentp()) {
            scopes.emplace_back(AstNode::dedotName(symp->nodep()->name()));
        }
        string path;
        for (auto it = scopes.crbegin(); it != scopes.crend(); ++it) {
            if (!path.empty()) path += '.';
            path += *it;
        }
        return path;
    }
    VSymEnt* findDottedRefSymp(AstNode* nodep, VSymEnt* lookupSymp, const string& dotted,
                               string& baddot, VSymEnt*& okSymp, bool* modportp = nullptr,
                               bool firstId = true, bool* upwardp = nullptr,
                               bool* connModportp = nullptr) {
        // Return scope to search for a relinked hierarchical reference
        // (AstVarXRef or AstEnumItemRef), or nullptr after error if not found
        // If modportp is given, set true when the reference went through a modport
        // If upwardp is given, set true when the reference is an upwards reference
        if (modportp) *modportp = false;
        if (connModportp) *connModportp = false;
        VSymEnt* dotSymp = m_statep->findDotted(nodep->fileline(), lookupSymp, dotted, baddot,
                                                okSymp, firstId, nullptr,
                                                upwardp);  // Maybe nullptr
        // Indexes of signed types, decided as found (see V3LinkDot::wrapMarker), kept so
        if (dotSymp && dotted.find(V3LinkDot::wrapMarker()) != string::npos) {
            if (AstVarXRef* const refp = VN_CAST(nodep, VarXRef)) {
                refp->dotted(m_statep->dottedFound());
            } else if (AstEnumItemRef* const refp = VN_CAST(nodep, EnumItemRef)) {
                refp->dotted(m_statep->dottedFound());
            }
        }
        if (!dotSymp) {
            if (resolveAfterParam() || unelaborated()) return nullptr;  // Not reported here
            nodep->v3error(
                "Can't find definition of "
                << (!baddot.empty() ? AstNode::prettyNameQ(baddot) : nodep->prettyNameQ()) << '\n'
                << nodep->warnContextPrimary());
            return nullptr;
        }
        if (AstVarXRef* const xrefp = VN_CAST(nodep, VarXRef)) {
            xrefp->resolvedDotted(resolvedScopePath(dotSymp));
        }
        if (const AstVar* const varp = VN_CAST(dotSymp->nodep(), Var)) {
            if (const AstIfaceRefDType* const ifaceRefp
                = VN_CAST(varp->childDTypep(), IfaceRefDType)) {
                // An interface port left unconnected after an error was never specialized
                if (!m_statep->existsNodeSym(ifaceRefp->ifacep())) {
                    UASSERT_OBJ(V3Error::errorCount(), nodep, "Interface without symbol entry");
                    return nullptr;
                }
                if (ifaceRefp->modportp()) {
                    dotSymp = m_statep->getNodeSym(ifaceRefp->modportp());
                    if (modportp) *modportp = true;
                    if (connModportp) *connModportp = ifaceRefp->connModport();
                } else if (m_statep->existsNodeSym(ifaceRefp->ifacep())) {
                    dotSymp = m_statep->getNodeSym(ifaceRefp->ifacep());
                } else {
                    // Dead interface, so the port was already reported as not connected
                    return nullptr;
                }
            }
        } else if (const AstModportClockingRef* const clockingRefp
                   = VN_CAST(dotSymp->nodep(), ModportClockingRef)) {
            dotSymp = m_statep->getNodeSym(clockingRefp->clockingp());
        }
        return dotSymp;
    }

    static bool isParamedClassRefDType(const AstNode* classp) {
        while (const AstRefDType* const refp = VN_CAST(classp, RefDType))
            classp = refp->subDTypep();
        if (const AstClassRefDType* const classRefp = VN_CAST(classp, ClassRefDType)) {
            // Without #(), e.g. 'T' after 'typedef C T;', it is the default specialization
            // (IEEE 1800-2023 8.25.1), which V3Param has yet to create
            if (classRefp->paramsp() || classRefp->classp()->hasGParam()) return true;
            classp = classRefp->classp();
        }
        if (const AstClass* const clsp = VN_CAST(classp, Class)) {
            return LinkDotState::hasParamedBase(clsp);
        }
        return VN_IS(classp, ParamTypeDType);
    }
    bool isParamedClassRef(const AstNode* nodep) {
        // Is this a parameterized reference to a class, or a reference to class parameter
        if (const auto* classRefp = VN_CAST(nodep, ClassOrPackageRef)) {
            if (classRefp->paramsp()) return true;
            const auto* classp = classRefp->classOrPackageNodep();
            while (const auto* typedefp = VN_CAST(classp, Typedef)) classp = typedefp->subDTypep();
            return isParamedClassRefDType(classp);
        }
        return isParamedClassRefDType(nodep);
    }
    VSymEnt* getThisClassSymp() {
        VSymEnt* classSymp = m_ds.m_dotSymp;
        while (classSymp && !VN_IS(classSymp->nodep(), Class)) {
            classSymp = classSymp->parentp();
        }
        return classSymp;
    }
    // Link declaration specifiers without visiting the definition's body or processing
    // its prototype signature, so inheritance can classify methods before body traversal.
    const AstNodeFTask* resolveExternSpecifiers(AstNodeFTask* const nodep, VSymEnt* const scopep) {
        const VSymEnt* const foundp = scopep->findIdFallback("extern " + nodep->name());
        if (!foundp) return nullptr;
        const AstNodeFTask* const protop = VN_AS(foundp->nodep(), NodeFTask);
        // An out-of-block definition cannot have specifiers, so none are overwritten.
        nodep->isHideLocal(protop->isHideLocal());
        nodep->isHideProtected(protop->isHideProtected());
        nodep->isStatic(protop->isStatic());
        nodep->isVirtual(protop->isVirtual());
        nodep->lifetime(protop->lifetime());
        return protop;
    }
    // Is the current scope within the given class, including within its nested classes
    bool insideClass(const AstClass* classp) const {
        for (const VSymEnt* symp = m_curSymp; symp; symp = symp->parentp()) {
            if (symp->nodep() == classp) return true;
        }
        return false;
    }
    // 'randomize() with' target class not yet specialized; defer to post-V3Param pass
    bool randTargetUnresolved() const {
        return m_statep->forPrimary() && m_currentWithp && m_randMethodCallp && !m_randSymp;
    }
    // Declared in a scope inside the current 'with'
    bool declaredInWith(const string& name) const {
        for (VSymEnt* symp = m_curSymp;; symp = symp->fallbackp()) {
            UASSERT_OBJ(symp, m_currentWithp, "Lookup scope outside of 'with'");
            if (symp->findIdFlat(name)) return true;
            if (symp->nodep() == m_currentWithp) return false;
        }
    }
    // Is 'nodep', found in a class, read through an object (member variable or method)?
    static bool isObjectMember(const AstNode* nodep) {
        if (const AstVar* const varp = VN_CAST(nodep, Var)) return !varp->isParam();
        return VN_IS(nodep, NodeFTask);
    }
    // Is 'funcp' of 'classp' virtual, directly or by overriding a virtual method of a base
    // class (IEEE 1800-2023 8.20)
    bool isVirtualMethod(const AstNodeFTask* funcp, const AstClass* classp) const {
        if (funcp->isVirtual()) return true;
        for (const AstClassExtends* const cextp : classp->extendspList()) {
            AstClass* const basep = cextp->classOrNullp();
            if (!basep) continue;
            const VSymEnt* const foundp = m_statep->getNodeSym(basep)->findIdFlat(funcp->name());
            const AstNodeFTask* const baseFuncp
                = foundp ? VN_CAST(foundp->nodep(), NodeFTask) : nullptr;
            const AstClass* const baseClassp = foundp && foundp->parentp()
                                                   ? VN_CAST(foundp->parentp()->nodep(), Class)
                                                   : nullptr;
            if (baseFuncp && baseClassp && isVirtualMethod(baseFuncp, baseClassp)) return true;
        }
        return false;
    }
    // Is imported 'implp' an implementation of interface method 'ifSymp' (IEEE 1800-2023
    // 8.26.2)? If its class does not derive from the interface class, it needs a forwarding
    // override in the derived class to be reachable through the interface.
    bool inheritedImplements(const VSymEnt* implp, const VSymEnt* ifSymp, bool& needForwardr) {
        needForwardr = false;
        const AstNodeFTask* const implFuncp = VN_CAST(implp->nodep(), NodeFTask);
        if (!implFuncp || implFuncp->pureVirtual() || implFuncp->isStatic()) return false;
        const AstClass* const implClassp
            = implp->parentp() ? VN_CAST(implp->parentp()->nodep(), Class) : nullptr;
        const AstClass* const ifClassp
            = ifSymp->parentp() ? VN_CAST(ifSymp->parentp()->nodep(), Class) : nullptr;
        if (!implClassp || !ifClassp) return false;
        if (extendsClass(implClassp, ifClassp)) return true;
        if (!isVirtualMethod(implFuncp, implClassp)) return false;
        needForwardr = true;
        return true;
    }
    // Add 'implp' override to 'classp' that calls super.implp, so the C++ method of an
    // implemented interface class is overridden
    void addInterfaceForward(AstClass* classp, AstNodeFTask* implp, AstClass* implClassp) {
        FileLine* const flp = implp->fileline();
        AstVar* fvarp = nullptr;
        AstNodeFTask* newp;
        if (AstFunc* const implFuncp = VN_CAST(implp, Func)) {
            newp = new AstFunc{flp, implp->name(), VFlagChildDType{},
                               implFuncp->fvarp()->subDTypep()->cloneTree(false)};
            fvarp = newp->fvarp();
        } else {
            newp = new AstTask{flp, implp->name()};
        }
        newp->classMethod(true);
        newp->isVirtual(true);
        newp->lifetime(implp->lifetime());
        AstArg* argsp = nullptr;
        for (AstNode* const declp : implp->declspList()) {
            AstVar* const portp = VN_CAST(declp, Var);
            if (!portp || !portp->isIO() || portp->isFuncReturn()) continue;
            AstVar* const newPortp = portp->cloneTree(false);
            newp->addDeclsp(newPortp);
            argsp = AstNode::addNext(
                argsp, new AstArg{flp, "", new AstVarRef{flp, newPortp, VAccess::READ}});
        }
        AstNodeFTaskRef* callp;
        if (AstFunc* const implFuncp = VN_CAST(implp, Func)) {
            callp = new AstFuncRef{flp, implFuncp, argsp};
        } else {
            callp = new AstTaskRef{flp, VN_AS(implp, Task), argsp};
        }
        callp->classOrPackagep(implClassp);
        callp->superReference(true);
        if (fvarp) {
            newp->addStmtsp(new AstAssign{flp, new AstVarRef{flp, fvarp, VAccess::WRITE}, callp});
        } else {
            newp->addStmtsp(callp->makeStmt());
        }
        UINFO(9, indent() << "Interface forward " << newp);
        classp->addMembersp(newp);
    }
    void importDerivedClass(AstClass* derivedClassp, VSymEnt* baseSymp, AstClass* baseClassp) {
        // Also used for standard 'extends' from a base class
        UINFO(8, indent() << "importDerivedClass to " << derivedClassp << " from " << baseClassp);
        for (VSymEnt::const_iterator it = baseSymp->begin(); it != baseSymp->end(); ++it) {
            if (AstNode* baseSubp = it->second->nodep()) {
                UINFO(8, indent() << "  SymFunc " << baseSubp);
                const string impOrExtends
                    = baseClassp->isInterfaceClass() ? " implements " : " extends ";
                if (VN_IS(baseSubp, NodeFTask)) {
                    const VSymEnt* const foundp = m_curSymp->findIdFlat(baseSubp->name());
                    const AstNodeFTask* const baseFuncp = VN_CAST(baseSubp, NodeFTask);
                    if (!baseFuncp || !baseFuncp->pureVirtual()) continue;
                    bool needForward = false;
                    const bool existsInDerived
                        = foundp
                          && (!foundp->imported()
                              || inheritedImplements(foundp, it->second, needForward));
                    if (needForward && !derivedClassp->isInterfaceClass()) {
                        m_ifForwards.emplace(baseSubp->name(), foundp);
                    }
                    if (!existsInDerived && !derivedClassp->isInterfaceClass()
                        && !derivedClassp->isVirtual()) {
                        derivedClassp->v3error(
                            "Class " << derivedClassp->prettyNameQ() << impOrExtends
                                     << baseClassp->prettyNameQ()
                                     << " but is missing implementation for "
                                     << baseSubp->prettyNameQ() << " (IEEE 1800-2023 8.26)\n"
                                     << derivedClassp->warnContextPrimary() << '\n'
                                     << baseSubp->warnOther()
                                     << "... Location of interface class's function\n"
                                     << baseSubp->warnContextSecondary());
                    }
                    const auto itn = m_ifClassImpNames.find(baseSubp->name());
                    if (!existsInDerived && itn != m_ifClassImpNames.end()
                        && itn->second != baseSubp) {  // Not exact same function from diamond
                        derivedClassp->v3error(
                            "Class " << derivedClassp->prettyNameQ() << impOrExtends
                                     << baseClassp->prettyNameQ()
                                     << " but missing inheritance conflict resolution for "
                                     << baseSubp->prettyNameQ() << " (IEEE 1800-2023 8.26.6.1)\n"
                                     << derivedClassp->warnContextPrimary() << '\n'
                                     << baseSubp->warnOther()
                                     << "... Location of interface class's function\n"
                                     << baseSubp->warnContextSecondary());
                    }
                    m_ifClassImpNames.emplace(baseSubp->name(), baseSubp);
                }
                if (VN_IS(baseSubp, Constraint)) {
                    const VSymEnt* const foundp = m_curSymp->findIdFlat(baseSubp->name());
                    const AstConstraint* const baseFuncp = VN_CAST(baseSubp, Constraint);
                    if (!baseFuncp || !baseFuncp->isKwdPure()) continue;
                    const bool existsInDerived = foundp && !foundp->imported();
                    if (!existsInDerived && !derivedClassp->isInterfaceClass()
                        && !derivedClassp->isVirtual()) {
                        derivedClassp->v3error(
                            "Class " << derivedClassp->prettyNameQ() << impOrExtends
                                     << baseClassp->prettyNameQ()
                                     << " but is missing constraint implementation for "
                                     << baseSubp->prettyNameQ() << " (IEEE 1800-2023 18.5.2)\n"
                                     << derivedClassp->warnContextPrimary() << '\n'
                                     << baseSubp->warnOther()
                                     << "... Location of interface class's pure constraint\n"
                                     << baseSubp->warnContextSecondary());
                    }
                }
            }
        }
    }
    void classExtendImport(AstClass* nodep) {
        // A class reference might be to a class that is later in Ast due to
        // e.g. parameterization or referring to a "class (type T) extends T"
        // Resolve it so later Class:: references into its base classes work
        symIterateNull(nodep, m_statep->getNodeSym(nodep));
    }

    void checkDeclOrder(AstNode* nodep, AstNode* declp) {
        const uint32_t declTokenNum = declp->declTokenNum();
        if (!declTokenNum) return;  // Not implemented/valid on this object
        if (nodep->fileline()->tokenNum() < declTokenNum) {
            UINFO(1, "Related node " << nodep->fileline()->tokenNum() << " " << nodep);
            UINFO(1, "Related decl " << declTokenNum << " " << declp);
            nodep->v3error("Reference to "
                           << nodep->prettyNameQ() << " before declaration (IEEE 1800-2023 6.18)\n"
                           << nodep->warnMore()
                           << "... Suggest move the declaration before the reference, or use a "
                              "forward typedef\n"
                           << nodep->warnContextPrimary() << '\n'
                           << declp->warnOther() << "... Location of original declaration\n"
                           << declp->warnContextSecondary());
        }
    }
    void checkWildcardImportRef(const AstNode* nodep, const VSymEnt* foundp) {
        // IEEE 1800-2023 26.3: A reference must not match a name wildcard imported from
        // multiple packages, nor precede a declaration hiding a wildcard imported name
        if (foundp->importAmbiguous()) {
            nodep->v3error("Reference to " << nodep->prettyNameQ()
                                           << " is ambiguous, as wildcard imports of multiple"
                                              " packages define it (IEEE 1800-2023 26.3)");
        } else if (foundp->hidesWildcard()
                   && nodep->fileline()->tokenNum() < foundp->nodep()->fileline()->tokenNum()) {
            nodep->v3error("Reference to "
                           << nodep->prettyNameQ()
                           << " makes a wildcard imported name visible, so a later declaration "
                              "of the same name is illegal (IEEE 1800-2023 26.3)\n"
                           << nodep->warnContextPrimary() << '\n'
                           << foundp->nodep()->warnOther() << "... Location of declaration\n"
                           << foundp->nodep()->warnContextSecondary());
        }
        // IEEE 1800-2023 26.6: Checked once all references are known, see constructor.
        // Later passes do not look up all references again, so cannot check this.
        if (m_statep->forPrimary() && foundp->exportedWildcardp()) {
            m_wildcardExportRefs.push_back({nodep->fileline(), nodep->name(), foundp, m_curSymp});
        }
    }
    // Whether a reference finds the declaration of foundp also through an enclosing scope
    static bool foundOtherwise(const WildcardExportRef& ref) {
        // A name a wildcard export does not export is not a candidate of the importing scope,
        // so the lookup continues upward (IEEE 1800-2023 26.6), e.g. to a wildcard import in
        // $unit. The scopes up to the one holding the entry found have no entry of the name.
        const string& name = ref.name;
        VSymEnt* symp = ref.lookupSymp;
        while (symp && symp->findIdFlatNoRef(name) != ref.foundp) symp = symp->fallbackp();
        for (symp = symp ? symp->fallbackp() : nullptr; symp; symp = symp->fallbackp()) {
            const VSymEnt* const altp = symp->findIdFlatNoRef(name);
            if (!altp) continue;
            return altp->nodep() == ref.foundp->nodep()
                   && (!altp->exportedWildcardp() || altp->exportedWildcardp()->referenced());
        }
        return false;
    }
    void checkMemberDeclOrder(AstNode* nodep, AstMemberDType* declp) {
        const uint32_t declTokenNum = declp->fileline()->tokenNum();
        if (nodep->fileline()->tokenNum() < declTokenNum) {
            UINFO(1, "Related node " << nodep->fileline()->tokenNum() << " " << nodep);
            UINFO(1, "Related decl " << declTokenNum << " " << declp);
            nodep->v3error("Reference to "
                           << nodep->prettyNameQ() << " before declaration (IEEE 1800-2023 6.18)\n"
                           << nodep->warnMore()
                           << "... Suggest move the declaration before the reference\n"
                           << nodep->warnContextPrimary() << '\n'
                           << declp->warnOther() << "... Location of original declaration\n"
                           << declp->warnContextSecondary());
        }
    }

    static AstConst* makeTypeAsValueError(const AstNodeDType* const dtypep) {
        dtypep->v3error(
            "Data type used where a non-data type is expected: " << dtypep->prettyNameQ());
        return new AstConst{dtypep->fileline(), AstConst::BitFalseErroring{}};
    }

    void replaceWithCheckBreak(AstNode* oldp, AstNodeDType* newp) {
        // Flag now to avoid V3Broken throwing an internal error
        if (oldp->wouldBreak(newp)) {
            oldp->replaceWith(makeTypeAsValueError(newp));
        } else {
            oldp->replaceWith(newp);
        }
    }

    // Marks the current module to be revisited after the initial AST iteration
    void revisitLater(AstNode* deferredNodep) {
        // Need to revisit entire module to build up all the necessary context
        m_lastDeferredp = deferredNodep;
        m_modulesToRevisit.insert(std::make_pair(m_modp->name(), m_modp));
    }

    void updateVarUse(AstVar* nodep) {
        // Avoid dotted.PARAM false positive when in a parameter block
        // that is if ()'ed off by same dotted name as another block
        if (nodep && nodep->isParam()) nodep->usedParam(true);
    }

    // True if a reference typed with data type adtp also suits bdtp, of the same declaration
    // in another specialization
    static bool upwardDTypeCompatible(const AstNodeDType* adtp, const AstNodeDType* bdtp) {
        if (adtp->matchingDType(bdtp)) return true;
        // Each specialization has its own copy of an enum declared in the module,
        // interchangeable if its items are the same, e.g. for '.name()'
        const AstEnumDType* const aEnump = VN_CAST(adtp->skipRefToEnump(), EnumDType);
        const AstEnumDType* const bEnump = VN_CAST(bdtp->skipRefToEnump(), EnumDType);
        if (!aEnump || !bEnump || !aEnump->subDTypep()->matchingDType(bEnump->subDTypep())) {
            return false;
        }
        const AstEnumItem* aItemp = aEnump->itemsp();
        const AstEnumItem* bItemp = bEnump->itemsp();
        while (aItemp && bItemp) {
            const AstConst* const aValuep = VN_AS(aItemp->valuep(), Const);
            const AstConst* const bValuep = VN_AS(bItemp->valuep(), Const);
            if (aItemp->name() != bItemp->name() || !aValuep->num().isCaseEq(bValuep->num())) {
                return false;
            }
            aItemp = VN_AS(aItemp->nextp(), EnumItem);
            bItemp = VN_AS(bItemp->nextp(), EnumItem);
        }
        return !aItemp && !bItemp;
    }
    // Value of a constant at another width, sign extended or zero extended
    static V3Number constAtWidth(const AstConst* constp, int width, bool signExtend) {
        V3Number num{&constp->num(), width};
        if (signExtend) {
            num.opExtendS(constp->num(), constp->width());
        } else {
            num.opAssign(constp->num());
        }
        return num;
    }
    // True if refp, typed with parameter ap, also reads parameter bp of another instance
    static bool upwardParamCompatible(const AstNode* refp, const AstVar* ap, const AstVar* bp) {
        if (upwardDTypeCompatible(ap->dtypep(), bp->dtypep())) return true;
        // Integral values of different widths read the same under a widening cast or
        // extension, e.g. 'int'(mid.P)', if equal once extended as it does, unlike in a
        // self-determined context, e.g. '{mid.P}'
        const AstNode* const extp = refp->backp();
        const bool signExtend = VN_IS(extp, ExtendS);
        const AstConst* const aConstp = VN_CAST(ap->valuep(), Const);
        const AstConst* const bConstp = VN_CAST(bp->valuep(), Const);
        if (!(VN_IS(extp, Extend) || signExtend) || !aConstp || !bConstp
            || aConstp->num().isOpaque() || bConstp->num().isOpaque()
            || aConstp->isSigned() != bConstp->isSigned()
            || extp->width() < std::max(aConstp->width(), bConstp->width())) {
            return false;
        }
        return constAtWidth(aConstp, extp->width(), signExtend)
            .isCaseEq(constAtWidth(bConstp, extp->width(), signExtend));
    }
    // Key of an upwards reference in the current scope's module, which all its instances share
    string upwardRefKey(const string& inlinedDots, const string& dotted,
                        const string& name) const {
        const AstNode* modp = m_modSymp->nodep();
        if (const AstCell* const cellp = VN_CAST(modp, Cell)) modp = cellp->modp();
        return modp->name() + " " + inlinedDots + " " + dotted + "." + name;
    }
    // Ports of a task/function, including the function return variable
    static std::vector<const AstVar*> ftaskPorts(const AstNodeFTask* ftaskp) {
        std::vector<const AstVar*> portps;
        for (const AstNode* nodep = ftaskp->declsp(); nodep; nodep = nodep->nextp()) {
            const AstVar* const varp = VN_CAST(nodep, Var);
            if (varp && varp->isIO()) portps.push_back(varp);
        }
        return portps;
    }
    // True if a call typed with task/function ap is also valid for bp. V3Width bound the
    // call's named arguments by the port names of ap, so these must be the same too.
    static bool sameFTaskSignature(const AstNodeFTask* ap, const AstNodeFTask* bp) {
        if (ap->type() != bp->type()) return false;
        const std::vector<const AstVar*> aPortps = ftaskPorts(ap);
        const std::vector<const AstVar*> bPortps = ftaskPorts(bp);
        if (aPortps.size() != bPortps.size()) return false;
        for (size_t i = 0; i < aPortps.size(); ++i) {
            if (aPortps[i]->direction() != bPortps[i]->direction()
                || aPortps[i]->name() != bPortps[i]->name()
                || !upwardDTypeCompatible(aPortps[i]->dtypep(), bPortps[i]->dtypep())) {
                return false;
            }
        }
        return true;
    }
    // True if tasks/functions ap and bp have the same defaults for the ports the call refp
    // gives a default value, which V3WidthCommit kept for dotted calls
    static bool sameFTaskDefaults(const AstNodeFTask* ap, const AstNodeFTask* bp,
                                  const AstNodeFTaskRef* refp) {
        const std::vector<const AstVar*> aPortps = ftaskPorts(ap);
        const std::vector<const AstVar*> bPortps = ftaskPorts(bp);
        const AstArg* argp = refp->argsp();
        for (size_t i = 0; i < aPortps.size() && argp; ++i) {
            if (aPortps[i]->isFuncReturn()) continue;  // Not an argument, as in V3Task
            const AstNode* const aValuep = aPortps[i]->valuep();
            const AstNode* const bValuep = bPortps[i]->valuep();
            if (argp->defaulted()
                && (aValuep ? !aValuep->sameTree(bValuep) : bValuep != nullptr)) {
                return false;
            }
            argp = VN_AS(argp->nextp(), Arg);
        }
        return true;
    }
    static bool isTypeDecl(const AstNode* nodep) {
        return VN_IS(nodep, Typedef) || VN_IS(nodep, ParamTypeDType) || VN_IS(nodep, Class);
    }
    // Find a type inherited by the class of the symbol table, where the class hides its name
    static VSymEnt* findInheritedType(const VSymEnt* symp, const string& name) {
        const AstClass* const classp = VN_CAST(symp->nodep(), Class);
        if (!classp) return nullptr;
        for (const AstClassExtends* cextp = classp->extendsp(); cextp;
             cextp = VN_AS(cextp->nextp(), ClassExtends)) {
            // Types are not inherited through 'implements' (IEEE 1800-2023 8.26.3), and a base
            // class still to be parameterized is not searched, as for other names
            AstClass* const basep = cextp->classOrNullp();
            if (!basep || cextp->isImplements()) continue;
            VSymEnt* const foundp = LinkDotState::getNodeSym(basep)->findIdFlat(name);
            if (foundp && isTypeDecl(foundp->nodep())) return foundp;
        }
        return nullptr;
    }
    static VSymEnt* findIdFallbackSkipMemberDType(VSymEnt* lookp, const string& name) {
        VSymEnt* shadowEntp = nullptr;  // Shadowing variable: not a type, kept for error report
        while (lookp) {
            VSymEnt* const foundp = lookp->findIdFlat(name);
            if (foundp && !VN_IS(foundp->nodep(), MemberDType)) {
                // Non-type entries are not type candidates
                // (IEEE 1800-2023 6.18); skip them so an inherited or enclosing
                // type is found, but keep one to preserve the "found: ..." error.
                if (isTypeDecl(foundp->nodep())) return foundp;
                if (!shadowEntp) shadowEntp = foundp;
                if (VSymEnt* const typep = findInheritedType(lookp, name)) return typep;
            }
            lookp = lookp->fallbackp();
        }
        return shadowEntp;
    }
    // Find a simple identifier upward, looking past named blocks
    static VSymEnt* findIdFallbackSkipBlocks(VSymEnt* lookp, const string& name) {
        // A block is never a valid variable operand, so look past it to an outer
        // variable as VCS does (else the reference could only be an error).
        // Keep the first block found to preserve the "found: ..." error.
        VSymEnt* blockEntp = nullptr;
        for (; lookp; lookp = lookp->fallbackp()) {
            VSymEnt* const foundp = lookp->findIdFlat(name);
            if (!foundp) continue;
            if (!VN_IS(foundp->nodep(), NodeBlock) && !VN_IS(foundp->nodep(), GenBlock)) {
                return foundp;
            }
            if (!blockEntp) blockEntp = foundp;
        }
        return blockEntp;
    }

    void symIterateChildren(AstNode* nodep, VSymEnt* symp) {
        // Iterate children, changing to given context, with restore to old context
        VL_RESTORER_COPY(m_ds);
        VL_RESTORER(m_curSymp);
        m_curSymp = symp;
        m_ds.init(m_curSymp);
        iterateChildren(nodep);
    }
    void symIterateNull(AstNode* nodep, VSymEnt* symp) {
        // Iterate node, changing to given context, with restore to old context
        VL_RESTORER_COPY(m_ds);
        VL_RESTORER(m_curSymp);
        m_curSymp = symp;
        m_ds.init(m_curSymp);
        iterateNull(nodep);
    }
    const AstNodeDType* getExprDTypep(const AstNodeExpr* selp) {
        while (const AstNodePreSel* const sp = VN_CAST(selp, NodePreSel)) selp = sp->fromp();
        if (const AstMemberRef* const memberRefp = VN_CAST(selp, MemberRef)) {
            if (const AstNodeDType* dtypep = getExprDTypep(memberRefp->fromp())) {
                if (m_statep->forPrimary() && isParamedClassRefDType(dtypep)) {
                    // Members are not known until V3Param specializes the class
                    m_ds.m_unresolvedClass = true;
                    return nullptr;
                }
                if (const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType)) {
                    const AstClass* const classp = classRefp->classp();
                    if (m_statep->forPrimary() && hasUnresolvedBase(classp)) {
                        // Inherited members are unknown until V3Param specializes the base
                        m_ds.m_unresolvedClass = true;
                        return nullptr;
                    }
                    const bool found = classp->existsMember(
                        [&dtypep, name = selp->name()](const AstClass*, const AstVar* nodep) {
                            dtypep = nodep->childDTypep();
                            return nodep->name() == name;
                        });
                    if (found) return dtypep->elemDTypep();
                    selp->v3error("Class " << classRefp->prettyNameQ()
                                           << " does not contain field " << selp->prettyNameQ());
                } else {
                    selp->v3fatalSrc("Member selection on expression of type "
                                     << dtypep->prettyDTypeNameQ()
                                     << ", which is not a class type");
                }
            }
        } else if (const AstNodeVarRef* const varRefp = VN_CAST(selp, NodeVarRef)) {
            return varRefp->varp()->childDTypep()->elemDTypep();
        } else if (const AstNodeFTaskRef* const ftaskRefp = VN_CAST(selp, NodeFTaskRef)) {
            // The type a function returns, of a method of the class of the object it is
            // called on, as that object's type declares it
            const AstNodeFTask* ftaskp = ftaskRefp->taskp();
            if (const AstMethodCall* const callp = VN_CAST(selp, MethodCall)) {
                const AstNodeDType* const fromDtp = getExprDTypep(callp->fromp());
                if (!fromDtp) return nullptr;
                // Type references may remain unresolved in the primary pass, and a method of a
                // parameterized class returns its type once the class is specialized
                if (m_statep->forPrimary()
                    && (!fromDtp->skipRefOrNullp() || isParamedClassRefDType(fromDtp))) {
                    m_ds.m_unresolvedClass = true;
                    return nullptr;
                }
                const AstClassRefDType* const classRefp
                    = VN_CAST(fromDtp->skipRefOrNullp(), ClassRefDType);
                if (!classRefp) return nullptr;
                if (m_statep->forPrimary() && hasUnresolvedBase(classRefp->classp())) {
                    m_ds.m_unresolvedClass = true;
                    return nullptr;
                }
                // The last found overrides those of the base classes
                ftaskp = nullptr;
                classRefp->classp()->foreachMember(
                    [&ftaskp, name = callp->name()](AstClass*, AstFunc* funcp) {
                        if (funcp->name() == name) ftaskp = funcp;
                    });
            }
            if (ftaskp && ftaskp->fvarp()) {
                // The return type of a function not visited yet is linked in a later pass,
                // which the caller defers to
                const AstNodeDType* const dtypep = ftaskp->fvarp()->subDTypep();
                return dtypep->skipRefOrNullp() ? dtypep->elemDTypep() : dtypep;
            }
        }
        return nullptr;
    }
    // Whether a base class of 'classp' is not yet specialized
    static bool hasUnresolvedBase(const AstClass* classp) {
        while (const AstClassExtends* const cextp = classp->extendsp()) {
            classp = cextp->classOrNullp();
            if (!classp) return true;
        }
        return false;
    }
    static bool isUnpackedArrayDType(const AstNodeDType* dtypep) {
        const AstNodeDType* const skippedp = dtypep->skipRefp();
        return VN_IS(skippedp, BracketArrayDType) || VN_IS(skippedp, UnpackArrayDType);
    }
    // Introduce implicit parameters for modules with generic interfaces
    void addImplicitParametersOfGenericIface(AstCell* const nodep) {
        // Get Param number
        int paramNum = 1 + static_cast<int>(nodep->paramspList().size());

        // Add each implicit parameter type
        for (const AstPin* const pinp : VNList<AstPin>{nodep->pinsp()}) {
            const AstVar* const modIfaceVarp = pinp->modVarp();
            if (!modIfaceVarp || !modIfaceVarp->isIfaceRef()
                || !VN_IS(modIfaceVarp->childDTypep()->elemDTypep(), IfaceGenericDType)) {
                continue;
            }
            AstNode* exprp = pinp->exprp();
            if (!exprp) {
                modIfaceVarp->v3error("Interface port "
                                      << modIfaceVarp->prettyNameQ()
                                      << " is not connected to interface/modport pin expression");
                continue;
            }
            while (const AstNodePreSel* const preSelp = VN_CAST(exprp, NodePreSel)) {
                exprp = preSelp->fromp();
            }
            // Resolve pin expression to the enclosing module's port Var. At primary
            // LinkDot the expression may still be an AstParseRef, so also look up by name.
            AstVar* enclosingVarp = nullptr;
            // A VarXRef is a hierarchical reference to an interface instance
            const AstNodeVarRef* const varRefp = VN_CAST(exprp, NodeVarRef);
            if (const AstVarRef* const localRefp = VN_CAST(exprp, VarRef)) {
                enclosingVarp = localRefp->varp();
            } else if (const AstParseRef* const parseRefp = VN_CAST(exprp, ParseRef)) {
                if (m_modp) {
                    if (VSymEnt* const symp
                        = m_statep->getNodeSym(m_modp)->findIdFlat(parseRefp->name())) {
                        enclosingVarp = VN_CAST(symp->nodep(), Var);
                    }
                }
            }
            // A whole interface array connects only to a generic interface array port, or to
            // the ports of an array of instances (IEEE 1800-2023 23.3.3.5)
            const bool wholeArray = exprp == pinp->exprp() && enclosingVarp
                                    && isUnpackedArrayDType(enclosingVarp->childDTypep());
            if (enclosingVarp && enclosingVarp->isIfaceRef() && enclosingVarp->pinNum()
                && (!wholeArray || nodep->rangep()
                    || isUnpackedArrayDType(modIfaceVarp->childDTypep()))) {
                // An interface port of the enclosing module (#7454), generic or named,
                // refers to a concrete interface only once that module is specialized, so
                // emit a placeholder __VGIfaceParam pin carrying a VarRef to the outer port.
                // V3Param rewrites it to the concrete IfaceRefDType then (see
                // ParamProcessor::resolveGenericIfaceForwardingPins for the ordering
                // constraint that keeps the rewrite inside V3Param).
                AstVarRef* const fwdRefp
                    = new AstVarRef{exprp->fileline(), enclosingVarp, VAccess::READ};
                AstPin* const newPinp = new AstPin{
                    pinp->fileline(), paramNum, "__VGIfaceParam" + modIfaceVarp->name(), fwdRefp};
                newPinp->param(true);
                newPinp->modportName(pinp->modportName());
                visit(newPinp);
                nodep->addParamsp(newPinp);
            } else if (varRefp) {
                const AstVar* const varp = varRefp->varp();
                const AstIfaceRefDType* const refp
                    = VN_CAST(varp->childDTypep()->elemDTypep(), IfaceRefDType);
                // An interface instance; not a virtual interface (IEEE 1800-2023 25.9)
                if (refp && refp->cellp()) {
                    AstIface* const ifacep = VN_AS(refp->cellp()->modp(), Iface);
                    AstIfaceRefDType* newIfaceRefp;
                    // The port takes the modport the connection names (IEEE 1800-2023 25.5),
                    // unless it names its own, so the connections of one view share a
                    // specialization
                    if (VN_AS(modIfaceVarp->childDTypep()->elemDTypep(), IfaceGenericDType)
                            ->isModport()) {
                        newIfaceRefp = new AstIfaceRefDType{refp->fileline(), m_modp->name(),
                                                            ifacep->name()};
                    } else if (pinp->explicitModport()) {
                        newIfaceRefp = new AstIfaceRefDType{refp->fileline(), pinp->fileline(),
                                                            m_modp->name(), ifacep->name(),
                                                            pinp->modportName()};
                        newIfaceRefp->connModport(true);
                    } else if (refp->modportp()) {
                        newIfaceRefp = new AstIfaceRefDType{
                            refp->fileline(), refp->modportFileline(), m_modp->name(),
                            ifacep->name(), refp->modportName()};
                    } else {
                        newIfaceRefp = new AstIfaceRefDType{refp->fileline(), m_modp->name(),
                                                            ifacep->name()};
                    }
                    newIfaceRefp->ifacep(ifacep);
                    for (const AstPin* const paramp : refp->cellp()->paramspList()) {
                        // A hierarchical reference's instance has parameter values of another
                        // module, which cannot be evaluated here
                        if (VN_IS(exprp, VarXRef) && !VN_IS(paramp->exprp(), Const)) {
                            exprp->v3warn(E_UNSUPPORTED,
                                          "Unsupported: Generic interface port connected to a "
                                          "hierarchical reference to an interface instance with "
                                          "a parameter value that is not a constant: "
                                              << exprp->prettyNameQ());
                            break;
                        }
                    }
                    if (refp->cellp()->paramsp()) {
                        newIfaceRefp->addParamsp(refp->cellp()->paramsp()->cloneTree(true));
                    }
                    AstPin* const newPinp
                        = new AstPin{pinp->fileline(), paramNum,
                                     "__VGIfaceParam" + modIfaceVarp->name(), newIfaceRefp};
                    newPinp->param(true);
                    visit(newPinp);
                    nodep->addParamsp(newPinp);
                } else {
                    varRefp->v3error("Generic interfaces can only connect to an interface and "
                                     << varp->prettyNameQ() << " is "
                                     << (varp->childDTypep()
                                             ? "of type " + varp->childDTypep()->prettyDTypeNameQ()
                                             : "not an interface"));
                }
            } else {
                exprp->v3error("Expected an interface but " << exprp->prettyNameQ()
                                                            << " is not an interface");
            }
            ++paramNum;
        }
    }

    // Returns true and issues error iff a task or function cannot be called through the scope
    // 'scopeSymp', as an instance of a hier_block, whose ports alone are accessible. Not before
    // the parameters are resolved, as V3LinkResolve marks the blocks after the first link, and
    // V3Param replaces an instance of one with its library, which has no such symbol.
    bool errorHierNonPortFTask(AstNodeFTaskRef* refp, const VSymEnt* scopeSymp) {
        if (!m_statep->forParamed()) return false;  // Reported once
        const AstCell* const cellp = VN_CAST(scopeSymp->nodep(), Cell);
        if (!cellp || !cellp->modp() || !cellp->modp()->hierBlock()) return false;
        // Only from outside the block: its own instance's scope is above a reference in it,
        // which its own run resolves, as for an upward reference by its module's name
        for (const VSymEnt* upp = m_curSymp; upp; upp = upp->parentp()) {
            if (upp == scopeSymp) return false;
        }
        refp->v3error("Cannot access non-port symbols inside hierarchical block");
        return true;
    }
    // Returns true and issues error iff 'varp' cannot be accesed with a VarXRef
    // in a hier_block given by 'scopeSymp'
    bool errorHierNonPort(AstVarXRef* refp, AstVar* varp, VSymEnt* scopeSymp) {
        // OK to access ports on hier_block
        if (varp->isIO()) return false;
        // OK if not an instance
        const AstCell* const cellp = VN_CAST(scopeSymp->nodep(), Cell);
        if (!cellp) return false;
        // Ok if not a hier_block
        const AstNodeModule* const modp = cellp->modp();
        if (!modp->hierBlock()) return false;
        // Bad
        refp->v3error("Cannot access non-port symbols inside hierarchical block");
        return true;
    }

#define LINKDOT_VISIT_START() \
    VL_RESTORER(m_indent); \
    ++m_indent;

    string indent() const {
        string result = "";
        result.insert(0, m_indent, ':');
        return result + " ";
    }

    // VISITORS
    void visit(AstNetlist* nodep) override {
        // Recurse..., backward as must do packages before using packages
        iterateChildrenBackwardsConst(nodep);
    }
    void visit(AstTypeTable* nodep) override {
        // A type parameter's value V3Param moved here still has a modport to link
        for (AstNode* typep = nodep->typesp(); typep; typep = typep->nextp()) {
            if (AstIfaceRefDType* const irefp = VN_CAST(typep, IfaceRefDType)) iterate(irefp);
        }
    }
    // The scope for the internal cover sequence of the sequence method of refp: the
    // innermost of the current module and the generate blocks enclosing the method that
    // declares the sequence or a variable the instance references, or holds the loop of a
    // genvar it references, so the cover sees them all and the method sees the variable the
    // cover sets. The same applies to the variables of the cover's clock clockp, if any. Null if
    // a declaration is in none of them nor in a package.
    AstNode* sequenceMethodScope(AstSchemaRef* refp, AstSenItem* clockp) const {
        // The symbol of a module below the top is that of its instance, as is the parent symbol
        // of each of its declarations. Scopes enclosing the method, innermost first.
        std::vector<const VSymEnt*> scopes;
        for (const VSymEnt* symp = m_genBlockp ? m_statep->getNodeSym(m_genBlockp) : m_modSymp;
             symp; symp = symp->parentp()) {
            scopes.push_back(symp);
            if (symp == m_modSymp) break;
        }
        UASSERT_OBJ(scopes.back() == m_modSymp, refp, "Scope not under its module");
        size_t innermost = scopes.size() - 1;
        const auto declaredIn = [&](AstNode* declp) {
            const VSymEnt* const parentSymp = LinkDotState::getNodeSym(declp)->parentp();
            if (VN_IS(parentSymp->nodep(), Package)) return true;
            const auto it = std::find(scopes.begin(), scopes.end(), parentSymp);
            if (it == scopes.end()) return false;
            innermost = std::min(innermost, static_cast<size_t>(it - scopes.begin()));
            return true;
        };
        if (!declaredIn(refp->schemap())) return nullptr;
        // A genvar has a value only in the loop it is assigned by, enclosing the method
        const auto undeclared = [&](const AstVarRef* varRefp) {
            if (!varRefp->varp()->isGenVar()) return !declaredIn(varRefp->varp());
            innermost = 0;
            return false;
        };
        if (refp->exists(undeclared)) return nullptr;
        for (AstNode* itemp = clockp; itemp; itemp = itemp->nextp()) {
            if (itemp->exists(undeclared)) return nullptr;
        }
        if (innermost == scopes.size() - 1) return m_modp;
        return VN_AS(scopes[innermost]->nodep(), GenBlock);
    }
    // Replace sequence method 'triggered' or 'matched' nodep, returning the variable it reads
    // The clock of the internal cover sequence is clockp, if not nullptr
    AstVar* replaceSequenceMethod(AstParseRef* nodep, AstSchemaRef* refp, AstSenItem* clockp) {
        // The instance moves to the scope of its internal cover sequence, so cannot reference
        // e.g. a property's formal, a task's variable, or another instance
        AstNode* scopep = sequenceMethodScope(refp, clockp);
        if (!scopep) {
            const AstVar* autoVarp = nullptr;
            refp->exists([&](const AstVarRef* varRefp) {
                if (varRefp->varp()->lifetime().isAutomatic()) autoVarp = varRefp->varp();
                return autoVarp != nullptr;
            });
            if (autoVarp && !inPropSpec(nodep)) {
                nodep->v3error("Sequence method "
                               << nodep->prettyNameQ()
                               << " on a sequence instance referencing automatic variable "
                               << autoVarp->prettyNameQ() << " (IEEE 1800-2023 16.6).\n"
                               << nodep->warnMore()
                               << "... Only a procedural concurrent assertion can reference an"
                                  " automatic variable");
            } else {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported: sequence method "
                                  << nodep->prettyNameQ()
                                  << " on a sequence instance referencing a declaration not in"
                                     " its module, an enclosing generate block or a package.");
            }
            VL_DO_CLEAR(pushDeletep(refp), refp = nullptr);  // Null: no sequence to follow
            scopep = m_modp;
        }
        AstSenItem* const sensesp = refp && clockp ? clockp->cloneTree(true) : nullptr;
        AstVar* const varp
            = nodep->name() == "matched"
                  ? V3AssertCommon::newSequenceEndCount(
                        nodep->fileline(), scopep, m_seqMatchedNames.get(nodep), refp, sensesp)
                  : V3AssertCommon::newSequenceEvent(
                        nodep->fileline(), scopep, m_seqTriggeredNames.get(nodep), refp, sensesp);
        replaceWithSequenceMethod(nodep, varp);
        return varp;
    }
    // The variables of the sequence method nodep of sequence seqp
    SequenceMethodVars& sequenceMethodVars(const AstParseRef* nodep, const AstSequence* seqp) {
        if (nodep->name() == "matched") return m_seqMatchedCounts[seqp];
        return m_seqTriggeredEvents[seqp];
    }
    // The clock of a sequence method nodep of unclocked sequence seqp, inferred from the context
    // as for a sampled value function (IEEE 1800-2023 16.13.6, 16.9.3): the clocking event of
    // the enclosing sequence declaration, assertion or property declaration, else the clock
    // inferred for the enclosing procedure (IEEE 1800-2023 16.14.6). Nullptr if seqp is clocked,
    // or if none applies, so default clocking does.
    static AstSenItem* methodContextClock(const AstNode* nodep, const AstSequence* seqp) {
        if (VN_IS(seqp->exprp(), SClocked)) return nullptr;
        for (const AstNode* abovep = nodep->aboveLoopp(); abovep; abovep = abovep->aboveLoopp()) {
            if (const AstSClocked* const clockedp = VN_CAST(abovep, SClocked)) {
                return clockedp->sensesp();
            } else if (const AstPropSpec* const specp = VN_CAST(abovep, PropSpec)) {
                if (specp->sensesp()) return specp->sensesp();
            } else if (const AstAlways* const alwaysp = VN_CAST(abovep, Always)) {
                AstSenItem* const itemp
                    = alwaysp->sentreep() ? alwaysp->sentreep()->sensesp() : nullptr;
                if (itemp && !itemp->nextp() && itemp->edgeType().anEdge()) return itemp;
                return nullptr;
            } else if (VN_IS(abovep, NodeProcedure)) {
                return nullptr;
            }
        }
        return nullptr;
    }
    // True if nodep is in the property of a concurrent assertion
    static bool inPropSpec(const AstNode* nodep) {
        for (const AstNode* abovep = nodep->aboveLoopp(); abovep; abovep = abovep->aboveLoopp()) {
            if (VN_IS(abovep, PropSpec)) return true;
        }
        return false;
    }
    void replaceWithSequenceMethod(AstParseRef* nodep, AstVar* varp) {
        // The values of the methods do not depend on the start of the match (IEEE 1800-2023
        // 16.13.6). 'triggered' is the triggered state of an event fired at each end point of
        // the instance, as for a sequence event control. 'matched' holds at the first tick of
        // the clock it is read on after an end point (IEEE 1800-2023 F.6.1), so when the
        // sampled count of end points changed since the previous tick.
        FileLine* const flp = nodep->fileline();
        AstNodeExpr* newp;
        if (nodep->name() == "matched") {
            if (const char* const whatp = matchedIllegalContext(nodep)) {
                nodep->v3error("Sequence method 'matched' used " << whatp << ".");
            }
            newp = new AstLogNot{
                flp, new AstStable{flp, new AstVarRef{flp, varp, VAccess::READ}, nullptr}};
            // The replacement, iterated next, ends the dotted reference
            m_ds.init(m_curSymp);
        } else {
            newp = new AstMethodCall{flp, new AstVarRef{flp, varp, VAccess::READ}, "triggered"};
        }
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    // Where sequence method 'matched' at nodep is illegal, or nullptr if it is in a sequence
    // expression, the only place it can be used (IEEE 1800-2023 16.13.6)
    static const char* matchedIllegalContext(const AstNode* nodep) {
        for (const AstNode *belowp = nodep, *abovep = nodep->aboveLoopp(); abovep;
             belowp = abovep, abovep = abovep->aboveLoopp()) {
            if (VN_IS(abovep, Past) || VN_IS(abovep, Stable) || VN_IS(abovep, Rose)
                || VN_IS(abovep, Fell) || VN_IS(abovep, Sampled) || VN_IS(abovep, Future)) {
                return "in a sampled value function (IEEE 1800-2023 16.9.3)";
            }
            const AstAbortOn* const abortp = VN_CAST(abovep, AbortOn);
            if (abortp && abortp->condp() == belowp) {
                return "in an abort condition (IEEE 1800-2023 16.12.14)";
            }
            if (const AstPropSpec* const specp = VN_CAST(abovep, PropSpec)) {
                if (specp->propp() == belowp) return nullptr;
                if (specp->disablep() == belowp) {
                    return "in a disable condition (IEEE 1800-2023 16.6)";
                }
                break;
            }
            if (VN_IS(abovep, DefaultDisable)) {
                return "in a disable condition (IEEE 1800-2023 16.6)";
            }
            if (VN_IS(abovep, Sequence) || VN_IS(abovep, Property)) return nullptr;
        }
        return "outside a sequence expression (IEEE 1800-2023 16.13.6)";
    }
    // Whether a reference that does not resolve is in code of an interface that is not
    // elaborated, see vifOnly. Such code is never executed, as virtual interfaces of the
    // interface can only be null, so the statements of its task or function, or process (also
    // of a continuous assignment or assertion), or the connection of a port of an instance,
    // are removed instead of reporting the reference.
    bool unelaborated() {
        if (!m_statep->vifOnly(m_modp)) return false;
        AstNode* const unelabp = m_ftaskp                     ? static_cast<AstNode*>(m_ftaskp)
                                 : m_procp                    ? static_cast<AstNode*>(m_procp)
                                 : m_pinp && !m_pinp->param() ? static_cast<AstNode*>(m_pinp)
                                                              : nullptr;
        if (!unelabp) return false;
        // References in one are visited together, so it is last if already found
        if (m_unelabps.empty() || m_unelabps.back() != unelabp) {
            UINFO(4, "Remove unelaborated " << unelabp);
            m_unelabps.push_back(unelabp);
        }
        return true;
    }
    // Remove the statements of a body other than declarations and named blocks, which may be
    // referenced by name, returning whether a named block is kept. A named block in another
    // statement, which does not name a scope, moves before it, at the same hierarchical path.
    bool removeStatements(AstNode* stmtsp) {
        bool keptNamed = false;
        for (AstNode *stmtp = stmtsp, *nextp; stmtp; stmtp = nextp) {
            nextp = stmtp->nextp();
            if (VN_IS(stmtp, Var) || VN_IS(stmtp, Typedef)) continue;
            if (AstNodeBlock* const blockp = VN_CAST(stmtp, NodeBlock)) {
                if (removeBlockStatements(blockp)) {
                    keptNamed = true;
                    continue;
                }
            } else {
                for (AstNodeBlock* const namedp : LinkDotNamedBlocksVisitor::find(stmtp)) {
                    stmtp->addHereThisAsNext(namedp->unlinkFrBack());
                    removeBlockStatements(namedp);
                    keptNamed = true;
                }
            }
            VL_DO_DANGLING(pushDeletep(stmtp->unlinkFrBack()), stmtp);
        }
        return keptNamed;
    }
    // Remove the statements of a block, returning whether it is kept, being or holding a named
    // block
    bool removeBlockStatements(AstNodeBlock* blockp) {
        bool keep = removeStatements(blockp->stmtsp()) || !blockp->unnamed();
        if (AstFork* const forkp = VN_CAST(blockp, Fork)) {
            for (AstForkItem *itemp = forkp->forksp(), *nextItemp; itemp; itemp = nextItemp) {
                nextItemp = VN_AS(itemp->nextp(), ForkItem);
                if (removeStatements(itemp->stmtsp())) {
                    keep = true;
                } else {
                    VL_DO_DANGLING(pushDeletep(itemp->unlinkFrBack()), itemp);
                }
            }
        }
        return keep;
    }
    void removeUnelaborated() {
        for (AstNode* const nodep : m_unelabps) {
            if (AstNodeFTask* const ftaskp = VN_CAST(nodep, NodeFTask)) {
                removeStatements(ftaskp->stmtsp());
                ftaskp->unelaborated(true);
                // A function's return value is no longer set
                ftaskp->fileline(new FileLine{ftaskp->fileline()});
                ftaskp->fileline()->warnOff(V3ErrorCode::NORETURN, true);
            } else if (AstPin* const pinp = VN_CAST(nodep, Pin)) {
                // Left unconnected
                AstNode* const exprp = pinp->exprp()->unlinkFrBack();
                VL_DO_DANGLING(pushDeletep(exprp), exprp);
            } else {
                AstNodeProcedure* const procp = VN_AS(nodep, NodeProcedure);
                if (AstAlways* const alwaysp = VN_CAST(procp, Always)) {
                    if (AstSenTree* const sentreep = alwaysp->sentreep()) {
                        VL_DO_DANGLING(pushDeletep(sentreep->unlinkFrBack()), sentreep);
                    }
                }
                removeStatements(procp->stmtsp());
            }
        }
        m_unelabps.clear();
    }
    void visit(AstNodeModule* nodep) override {
        if (nodep->dead()) return;
        LINKDOT_VISIT_START();
        UINFO(8, indent() << "visit " << nodep);
        VL_RESTORER(m_genericIfaceModule);
        VL_RESTORER_CLEAR(m_seqTriggeredEvents);
        VL_RESTORER_CLEAR(m_seqMatchedCounts);
        if (const AstModule* const modp = VN_CAST(nodep, Module)) {
            m_genericIfaceModule = modp->hasGenericIface();
        }
        checkNoDot(nodep);
        m_ds.init(m_curSymp);
        m_ds.m_dotSymp = m_curSymp = m_modSymp
            = m_statep->getNodeSym(nodep);  // Until overridden by a SCOPE
        m_cellp = nullptr;
        m_modp = nodep;
        m_modportNum = 0;
        iterateChildren(nodep);
        removeUnelaborated();
        m_modp = nullptr;
        m_ds.m_dotSymp = m_curSymp = m_modSymp = nullptr;
        m_ds.m_dotPos = DP_NONE;
        m_ds.m_dotErr = false;
    }
    void visit(AstScope* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(8, indent() << "visit " << nodep);
        checkNoDot(nodep);
        VL_RESTORER(m_modSymp);
        VL_RESTORER(m_curSymp);
        m_ds.m_dotSymp = m_curSymp = m_modSymp = m_statep->getScopeSym(nodep);
        iterateChildren(nodep);
        m_ds.m_dotSymp = m_curSymp = m_modSymp = nullptr;
    }
    void visit(AstCellInline* nodep) override {
        LINKDOT_VISIT_START();
        checkNoDot(nodep);
        UASSERT_OBJ(m_statep->forScopeCreation(), nodep, "CellInline should not exist yet");
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    void visit(AstCell* nodep) override {
        // Cell: Recurse inside or cleanup not founds
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        checkNoDot(nodep);
        VL_RESTORER_CLEAR(m_usedPins);
        UASSERT_OBJ(nodep->modp(), nodep,
                    "Instance has unlinked module");  // V3LinkCell should have errored out
        VL_RESTORER(m_cellp);
        VL_RESTORER(m_pinSymp);
        VL_RESTORER(m_curSymp);
        {
            m_cellp = nodep;
            // An instance from a bind to an instance path is only in the scopes of the instances
            // on the path (see LinkDotFindVisitor::visit(AstCell)), so resolve its pins there
            if (nodep->pathBind() && m_statep->forPrimary() && m_statep->existsNodeSym(nodep)) {
                m_curSymp = m_statep->getNodeSym(nodep)->parentp();
            }
            if (VN_IS(nodep->modp(), NotFoundModule)) {
                // Prevent warnings about missing pin connects
                if (nodep->pinsp()) nodep->pinsp()->unlinkFrBackWithNext()->deleteTree();
                if (nodep->paramsp()) nodep->paramsp()->unlinkFrBackWithNext()->deleteTree();
            }
            // Need to pass the module info to this cell, so we can link up the pin names
            // However can't use m_curSymp as pin connections need to use the
            // instantiator's symbols
            else {
                m_pinSymp = m_statep->getNodeSym(nodep->modp());
                UINFO(4, indent() << "(Backto) visit " << nodep);
                // UINFOTREE(1, nodep, "", "linkcell");
                // UINFOTREE(1, nodep->modp(), "", "linkcemd");
                iterateChildren(nodep);

                if (m_statep->forPrimary())
                    if (const AstModule* const modp = VN_CAST(nodep->modp(), Module)) {
                        if (modp->hasGenericIface()) addImplicitParametersOfGenericIface(nodep);
                    }
            }
        }
        // Parent module inherits child's publicity
        // This is done bottom up in the LinkBotupVisitor stage
    }
    void visit(AstClassRefDType* nodep) override {
        // Cell: Recurse inside or cleanup not founds
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        // Can be under dot if called as package::class and that class resolves, so no checkNoDot
        VL_RESTORER_CLEAR(m_usedPins);
        UASSERT_OBJ(nodep->classp(), nodep, "ClassRef has unlinked class");
        UASSERT_OBJ(m_statep->forPrimary() || !nodep->paramsp() || V3Error::errorCount(), nodep,
                    "class reference parameter not removed by V3Param");
        VL_RESTORER(m_pinSymp);
        {
            // ClassRef's have pins, so track
            m_pinSymp = m_statep->getNodeSym(nodep->classp());
            UINFO(4, indent() << "(Backto) visit " << nodep);
            // UINFOTREE(1, nodep, "", "linkcell");
            // UINFOTREE(1, nodep->modp(), "", "linkcemd");
            iterateChildren(nodep);
        }
    }
    void visit(AstDefParam* nodep) override {
        // Not the target, as the pin LinkDotParamVisitor added for it is linked instead, and
        // V3Param finds the target in each instance of this module
        LINKDOT_VISIT_START();
        iterate(nodep->rhsp());
    }
    // Whether a hierarchical reference through a generate block also goes through an instance,
    // which V3Param does not relink once the blocks are elaborated (see relinkGenBlockPin)
    bool genBlockPathThroughInstance(const AstVarXRef* xrefp) const {
        if (!xrefp->containsGenBlock()) return false;
        VSymEnt* symp = m_curSymp;
        bool first = true;
        for (const string& name : VString::split(xrefp->dotted(), '.')) {
            symp = first ? symp->findIdFallback(name) : symp->findIdFlatOrShadowed(name);
            first = false;
            if (!symp || !VN_IS(symp->nodep(), GenBlock)) return true;
        }
        return false;
    }
    void visit(AstPin* nodep) override {
        // Pin: Link to submodule's port
        LINKDOT_VISIT_START();
        checkNoDot(nodep);
        if (AstParseRef* const refp
            = nodep->param() ? VN_CAST(nodep->exprp(), ParseRef) : nullptr) {
            // A type parameter's value is a type, which a variable of the same name does not
            // hide (IEEE 1800-2023 6.18), e.g. 'cls' in 'mailbox #(cls) fifo; cls cls;'. Other
            // values keep the usual lookup, which also checks the declaration order.
            const VSymEnt* const paramp
                = m_pinSymp ? m_pinSymp->findIdFlat(nodep->name()) : nullptr;
            const VSymEnt* const typep
                = paramp && VN_IS(paramp->nodep(), ParamTypeDType)
                      ? findIdFallbackSkipMemberDType(m_curSymp, refp->name())
                      : nullptr;
            if (typep && isTypeDecl(typep->nodep())
                && !isTypeDecl(m_curSymp->findIdFallback(refp->name())->nodep())) {
                refp->replaceWith(new AstRefDType{refp->fileline(), refp->name()});
                VL_DO_DANGLING(pushDeletep(refp), refp);
            }
        }
        {
            VL_RESTORER(m_pinp);
            m_pinp = nodep;
            if (m_statep->existsNodeSym(nodep)) {  // Defparam value, see LinkDotParamVisitor
                symIterateChildren(nodep, m_statep->getNodeSym(nodep));
                if (AstNode* const refp = defParamModuleRefp(nodep->exprp())) {
                    refp->v3warn(E_UNSUPPORTED, "Unsupported: defparam value using "
                                                    << refp->prettyNameQ()
                                                    << " of a module, for an instance not"
                                                       " under the defparam");
                    VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                    return;
                }
            } else {
                iterateChildren(nodep);
            }
        }
        // Pins can hold types for parameter overrides, but ports require expressions
        if (!nodep->param()) {
            if (AstNodeDType* const dtypep = VN_CAST(nodep->exprp(), NodeDType)) {
                dtypep->replaceWith(makeTypeAsValueError(dtypep));
                VL_DO_DANGLING(pushDeletep(dtypep), dtypep);
            }
        }
        if (m_statep->forPrimary()) {
            AstNode* exprp = nodep->exprp();
            if (AstUnlinkedRef* const unlinkedp = VN_CAST(exprp, UnlinkedRef)) {
                exprp = unlinkedp->refp();
            }
            // An element of an interface array reached hierarchically
            bool element = false;
            while (AstNodePreSel* const selp = VN_CAST(exprp, NodePreSel)) {
                exprp = selp->fromp();
                element = true;
            }
            AstVarXRef* const xrefp = VN_CAST(exprp, VarXRef);
            // Not resolved yet if resolved after V3Param, see visit(AstParseRef)
            if (xrefp && xrefp->varp() && xrefp->varp()->isIfaceRef()) {
                // Or the whole interface array, with the element selected after V3Param
                if (VN_IS(xrefp->varp()->subDTypep(), UnpackArrayDType)) element = true;
                if (element
                    && (xrefp->dotted().find("__BRA__??__KET__") != string::npos
                        || genBlockPathThroughInstance(xrefp))) {
                    nodep->v3error("Illegal port connection "
                                   << nodep->prettyNameQ()
                                   << ", hierarchical reference to an interface resolves through "
                                      "an arrayed instance or a generate block "
                                      "(IEEE 1800-2023 25.3)");
                }
            }
        }
        if (!nodep->modVarp()) {
            UASSERT_OBJ(m_pinSymp, nodep, "Pin not under instance?");
            VSymEnt* const foundp = m_pinSymp->findIdFlat(nodep->name());
            const char* const whatp = nodep->param() ? "parameter" : "pin";
            if (!foundp) {
                if (m_cellp && VN_IS(m_cellp->modp(), Primitive)
                    && (nodep->name() == "__paramNumber1" || nodep->name() == "__paramNumber2")) {
                    // Primitive parameter is really a delay2 we can just ignore
                    VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                    return;
                } else if (nodep->param() && !nodep->exprp() && !nodep->svDotName()
                           && nodep->paramPath().empty()) {
                    // Placeholder pin the parser makes for an empty '#()', to signal
                    // the user did type the '#()'. No further use, deleting.
                    VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                    return;
                } else if (m_statep->forPrimary() && m_inGenBlock && m_cellp
                           && m_pinSymp == m_statep->getNodeSym(m_cellp->modp())) {
                    // The instance may be in a generate block that is not elaborated, where
                    // it is legal (IEEE 1800-2023 27.4, 27.5), so check again after V3Param
                    return;
                } else {
                    const std::string suggest
                        = (nodep->param()
                               ? m_statep->suggestSymFlat(m_pinSymp, nodep->name(),
                                                          LinkNodeMatcherVarParam{}, false)
                               : m_statep->suggestSymFlat(m_pinSymp, nodep->name(),
                                                          LinkNodeMatcherVarIO{}, false));
                    const std::string decl
                        = ((m_cellp && m_cellp->modp())
                               ? "\n"s + nodep->warnMore() + "... Location of instance's "
                                     + m_cellp->modp()->verilogKwd() + " declaration\n"
                                     + m_cellp->modp()->warnContextSecondary()
                               : "");
                    nodep->v3warn(PINNOTFOUND,
                                  ucfirst(whatp)
                                      << " not found: " << nodep->prettyNameQ() << '\n'
                                      << (suggest.empty() ? "" : nodep->warnMore() + suggest)
                                      << '\n'
                                      << nodep->warnContextPrimary() << decl);
                    VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                    return;
                }
            }
            VVarType refVarType = VVarType::UNKNOWN;
            bool wrongPinType = false;
            if (AstVar* const varp = VN_CAST(foundp->nodep(), Var)) {
                if (varp->isIO() || varp->isParam() || varp->isIfaceRef()) {
                    refVarType = varp->varType();
                    nodep->modVarp(varp);
                    if (nodep->paramPath().empty() && m_statep->ownDefparamVar(varp)) {
                        // Overridden by the defparam in the parameter's scope (IEEE 1800-2023
                        // 23.10)
                        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                        return;
                    }
                } else {
                    wrongPinType = true;
                }
            } else if (AstParamTypeDType* const typep = VN_CAST(foundp->nodep(), ParamTypeDType)) {
                refVarType = typep->varType();
                nodep->modPTypep(typep);
            } else {
                wrongPinType = true;
            }
            // Don't connect parameter pin to module ports or vice versa
            if (nodep->param() != (refVarType == VVarType::GPARAM)) wrongPinType = true;
            if (wrongPinType) {
                string targetType = LinkDotState::nodeTextType(foundp->nodep());
                targetType = VString::aOrAn(targetType) + ' ' + targetType;
                if (nodep->param()) {
                    nodep->v3error("Instance attempts to override "
                                   << nodep->prettyNameQ() << " as a " << whatp << ", but it is "
                                   << targetType);
                } else {
                    nodep->v3error("Instance attempts to connect to "
                                   << nodep->prettyNameQ() << ", but it is " << targetType);
                }
                return;
            }
            markAndCheckPinDup(nodep, foundp->nodep(), whatp);
        }
        // Early return() above when deleted
    }

    // Return a reference in a defparam's value to a declaration in a module, maybe in a class
    // there. V3Param can't give the value of each instance of the module, when the instance the
    // defparam sets is not under it, as V3Param specializes that instance first
    static AstNode* defParamModuleRefp(AstNode* exprp) {
        AstNode* resultp = nullptr;
        exprp->foreach([&](AstNode* refp) {
            refp->foreachLink([&](AstNode** linkpp, const char*) {
                const AstNodeModule* modp = V3LinkDotIfaceCapture::findOwnerModule(*linkpp);
                while (VN_IS(modp, Class)) {
                    modp = V3LinkDotIfaceCapture::findOwnerModule(modp->aboveLoopp());
                }
                if (modp && !VN_IS(modp, Package)) resultp = refp;
            });
        });
        return resultp;
    }

    // Error if a pin connects a modport other than the modport of its interface port
    void checkPinModport(const AstNode* nodep, const AstModport* modportp) const {
        // IEEE 1800-2023 25.5: When both name a modport, the names shall be identical
        const VSymEnt* const foundp = m_pinSymp->findIdFlat(m_pinp->name());
        const AstVar* const portp = foundp ? VN_CAST(foundp->nodep(), Var) : nullptr;
        if (!portp) return;  // Reported by visit(AstPin)
        const AstNodeDType* const dtypep = portp->subDTypep()->elemDTypep(false);
        string portModport;
        if (const AstIfaceRefDType* const refp = VN_CAST(dtypep, IfaceRefDType)) {
            portModport = refp->modportName();
        } else if (const AstIfaceGenericDType* const genp = VN_CAST(dtypep, IfaceGenericDType)) {
            portModport = genp->modportName();
        }
        if (!portModport.empty() && portModport != modportp->name()) {
            nodep->v3error("Port " << portp->prettyNameQ() << " declared with modport "
                                   << AstNode::prettyNameQ(portModport)
                                   << " is connected to modport " << modportp->prettyNameQ()
                                   << " (IEEE 1800-2023 25.5)");
        }
    }

    // The modport of the port of the out-of-block export body a dot starts with, if it is the
    // port, as kept by LinkDotFindVisitor::moveIfaceExportBody only before an expression port.
    // laterBlockr is set if the port is hidden only by a named block declared after the dot.
    AstModport* exportPortModport(const AstDot* nodep, bool& laterBlockr) const {
        if (!m_exportBodyp) return nullptr;
        const AstParseRef* const refp = VN_CAST(nodep->lhsp(), ParseRef);
        if (!refp || refp->name() != m_exportBodyp->portName) return nullptr;
        // A name declared or imported in the task/function, such as an argument or a named block,
        // hides the port, as it does in the module
        const VSymEnt* const taskSymp = m_statep->getNodeSym(m_ftaskp);
        for (VSymEnt* symp = m_curSymp; symp && symp != m_modSymp; symp = symp->parentp()) {
            if (const VSymEnt* const foundp = symp->findIdFlat(refp->name())) {
                laterBlockr
                    = VN_IS(foundp->nodep(), NodeBlock)
                      && nodep->fileline()->tokenNum() < foundp->nodep()->fileline()->tokenNum();
                return nullptr;
            }
            if (symp == taskSymp) break;
        }
        return m_exportBodyp->modportp;
    }
    static bool isDotThisReference(const AstDot* nodep) {
        const AstParseRef* const refp = VN_CAST(nodep->lhsp(), ParseRef);
        return refp && refp->isThis();
    }
    static bool isDotSuperReference(const AstDot* nodep) {
        const AstParseRef* const refp = VN_CAST(nodep->lhsp(), ParseRef);
        return refp && refp->isSuper();
    }
    // Is the dot 'local::this.x' or 'local::super.x' (IEEE 1800-2023 18.7.1)
    static bool isDotLocalThisReference(const AstDot* nodep) {
        const AstDot* const localp = VN_CAST(nodep->lhsp(), Dot);
        const AstParseRef* const refp = localp ? VN_CAST(localp->rhsp(), ParseRef) : nullptr;
        return refp && localp->lhsp()->name() == "local::" && (refp->isThis() || refp->isSuper());
    }
    // Base class object member named by 'super.' in 'randomize() with' on this object
    VSymEnt* superMemberOfThisRandomize(const string& name) const {
        if (!m_ds.m_super || m_randMethodCallp) return nullptr;
        VSymEnt* const symp = m_ds.m_dotSymp->findIdFlat(name);
        return symp && isObjectMember(symp->nodep()) ? symp : nullptr;
    }

    void visit(AstDot* nodep) override {
        // Legal under a DOT: AstDot, AstParseRef, AstPackageRef, AstNodeSel, AstPackArrayDType
        //    also a DOT can be part of an expression, but only above plus
        //    AstFTaskRef are legal children
        // Dot(PackageRef, ParseRef(text))
        // Dot(Dot(ClassOrPackageRef,ClassOrPackageRef), ParseRef(text))
        // Dot(Dot(Dot(ParseRef(text), ...
        if (nodep->user3SetOnce()) return;
        LINKDOT_VISIT_START();
        UINFO(8, indent() << "visit " << nodep);
        UINFO(8, indent() << m_ds.ascii());
        VL_RESTORER(m_paramedScopeLhsp);
        const AstClassOrPackageRef* const rhsRefp = VN_CAST(nodep->rhsp(), ClassOrPackageRef);
        m_paramedScopeLhsp = m_paramedScopeLhsp == nodep || (rhsRefp && rhsRefp->paramsp())
                                 ? nodep->lhsp()
                                 : nullptr;
        bool laterBlock = false;
        AstModport* const exportModportp = exportPortModport(nodep, laterBlock);
        if (laterBlock) {
            // V3Begin cannot yet rewrite a path to a variable of a block declared after the
            // reference, so the port's prefix is dropped, as for the modport's other ports
            AstNode* const rhsp = nodep->rhsp()->unlinkFrBack();
            nodep->replaceWith(rhsp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            iterate(rhsp);
            return;
        }
        const DotStates lastStates = m_ds;
        const bool start = (m_ds.m_dotPos == DP_NONE);  // Save, as m_dotp will be changed
        const DotPosition initialDotPos = m_ds.m_dotPos;
        VL_RESTORER(m_randSymp);
        {
            if (start) {  // Starting dot sequence
                UINFOTREE(9, nodep, "", "dot-in");
                // Keep deferral from visit(AstMethodCall) for unspecialized rand target
                m_ds.init(m_curSymp, m_ds.m_unresolvedClass && randTargetUnresolved());
            }
            m_ds.m_dotp = nodep;  // Always, not just at start
            m_ds.m_dotPos = DP_FIRST;

            if (isDotLocalThisReference(nodep)) {
                // Resolve as 'this.'/'super.' of the scope calling 'randomize() with'
                AstDot* const localp = VN_AS(nodep->lhsp(), Dot);
                iterate(localp->lhsp());  // Checks that 'local::' is legal here
                m_randSymp = nullptr;
                localp->replaceWith(localp->rhsp()->unlinkFrBack());
                VL_DO_DANGLING(pushDeletep(localp), localp);
            }
            if (isDotThisReference(nodep)) {
                VSymEnt* classSymp = getThisClassSymp();
                // In 'randomize() with { this.member }', 'this' refers to randomized
                // object, not the calling class (IEEE 1800-2023 18.7)
                if (m_randSymp && m_currentWithp) classSymp = m_randSymp;
                if (!classSymp && randTargetUnresolved()) {
                    // Bind 'this' in post-V3Param pass
                } else if (!classSymp) {
                    nodep->v3error("'this' used outside class (IEEE 1800-2023 8.11)");
                    m_ds.m_dotErr = true;
                } else {
                    m_ds.m_dotSymp = classSymp;
                    UINFO(8, indent() << "this. " << m_ds.ascii());
                }
            } else if (isDotSuperReference(nodep)) {
                const VSymEnt* classSymp = getThisClassSymp();
                if (!classSymp) {
                    nodep->v3error("'super' used outside class (IEEE 1800-2023 8.15)");
                    m_ds.m_dotErr = true;
                } else {
                    const auto classp = VN_AS(classSymp->nodep(), Class);
                    const auto cextp = classp->extendsp();
                    if (!cextp) {
                        nodep->v3error("'super' used on non-extended class (IEEE 1800-2023 8.15)");
                        m_ds.m_dotErr = true;
                    } else {
                        if (m_statep->forPrimary()
                            && m_extendsParam.find(classp) != m_extendsParam.end()) {
                            UINFO(9, indent()
                                         << "deferring until post-V3Param: " << nodep->lhsp());
                            m_ds.m_unresolvedClass = true;
                        } else {
                            const auto baseClassp = cextp->classp();
                            UASSERT_OBJ(baseClassp, nodep, "Bad superclass");
                            m_ds.m_dotSymp = m_statep->getNodeSym(baseClassp);
                            m_ds.m_super = true;
                            UINFO(8, indent() << "super. " << m_ds.ascii());
                        }
                    }
                }
            } else if (exportModportp) {
                // The interface port of an out-of-block export body names the modport's
                // expression ports, as outside the interface (IEEE 1800-2023 25.5.4, 25.7)
                m_ds.m_dotSymp = m_statep->getNodeSym(exportModportp);
                m_ds.m_dotText = exportModportp->name();
            } else if (AstClassOrPackageRef* const lhsp
                       = VN_CAST(nodep->lhsp(), ClassOrPackageRef)) {
                // m_ds.m_dotText communicates the cell prefix between stages
                UINFO(8, indent() << "iter.lhs   " << m_ds.ascii() << " " << nodep);
                iterateAndNextNull(lhsp);
                if (!lhsp->classOrPackageSkipp() && lhsp->name() != "local::") {
                    revisitLater(nodep);
                    m_ds = lastStates;
                    // Resolve function args before bailing
                    if (AstNodeFTaskRef* const ftaskrefp = VN_CAST(nodep->rhsp(), NodeFTaskRef)) {
                        iterateAndNextNull(ftaskrefp->argsp());
                    }
                    return;
                }
                m_ds.m_dotPos = DP_PACKAGE;
                // nodep->lhsp() may be a new node
                if (AstClassOrPackageRef* const classOrPackageRefp
                    = VN_CAST(nodep->lhsp(), ClassOrPackageRef)) {
                    if (AstNode* const classOrPackageNodep
                        = classOrPackageRefp->classOrPackageSkipp()) {
                        m_ds.m_dotSymp = m_statep->getNodeSym(classOrPackageNodep);
                    }
                }
                UINFO(8, indent() << "iter.ldone " << m_ds.ascii() << " " << nodep);
            } else if (VN_IS(nodep->lhsp(), Dot) && VN_AS(nodep->lhsp(), Dot)->colon()) {
                // m_ds.m_dotText communicates the cell prefix between stages
                UINFO(8, indent() << "iter.lhs   " << m_ds.ascii() << " " << nodep);
                m_ds.m_dotPos = DP_PACKAGE;
                iterateAndNextNull(nodep->lhsp());
                // nodep->lhsp() may be a new node
                if (AstClassOrPackageRef* const crefp
                    = VN_CAST(nodep->lhsp(), ClassOrPackageRef)) {
                    if (!crefp->classOrPackageSkipp()) {
                        revisitLater(nodep);
                        m_ds = lastStates;
                        // Resolve function args before bailing
                        if (AstNodeFTaskRef* const ftaskrefp
                            = VN_CAST(nodep->rhsp(), NodeFTaskRef)) {
                            iterateAndNextNull(ftaskrefp->argsp());
                        }
                        return;
                    }
                }
                if (m_lastDeferredp == nodep->lhsp()) {
                    // LHS got deferred, so this node won't be resolved. Defer it too
                    m_ds = lastStates;
                    // Resolve function args before bailing
                    if (AstNodeFTaskRef* const ftaskrefp = VN_CAST(nodep->rhsp(), NodeFTaskRef)) {
                        iterateAndNextNull(ftaskrefp->argsp());
                    }
                    return;
                }
                UINFO(8, indent() << "iter.ldone " << m_ds.ascii() << " " << nodep);
            } else {
                m_ds.m_dotPos = DP_FIRST;
                m_ds.m_unresolvedGenericIface = false;
                UINFO(8, indent() << "iter.lhs   " << m_ds.ascii() << " " << nodep);
                iterateAndNextNull(nodep->lhsp());
                UINFO(8, indent() << "iter.ldone " << m_ds.ascii() << " " << nodep);
                if (m_ds.m_unresolvedGenericIface) {
                    m_ds.m_dotPos = initialDotPos;
                    return;
                }
                // UINFOTREE(9, nodep, "", "dot-lho");
            }
            if (m_statep->forPrimary() && isParamedClassRef(nodep->lhsp())) {
                // Dots of paramed classes will be linked after deparameterization
                UINFO(9, indent() << "deferring until post-V3Param: " << nodep->lhsp());
                m_ds.m_unresolvedClass = true;
            }
            if (m_ds.m_unresolvedCell
                && (VN_IS(nodep->lhsp(), CellRef) || VN_IS(nodep->lhsp(), CellArrayRef))) {
                m_ds.m_unlinkedScopep = nodep->lhsp();
            }
            if (m_ds.m_dotPos == DP_FIRST) m_ds.m_dotPos = DP_SCOPE;
            if (!m_ds.m_dotErr) {  // Once something wrong, give up
                // Top 'final' dot RHS is final RHS, else it's a
                // DOT(DOT(x,*here*),real-rhs) which we consider a RHS
                if (start && m_ds.m_dotPos == DP_SCOPE) m_ds.m_dotPos = DP_FINAL;
                UINFO(8, indent() << "iter.rhs   " << m_ds.ascii() << " " << nodep);
                // m_ds.m_dotSymp points at lhsp()'s symbol table, so resolve RHS under that
                iterateAndNextNull(nodep->rhsp());
                UINFO(8, indent() << "iter.rdone " << m_ds.ascii() << " " << nodep);
                // UINFOTREE(9, nodep, "", "dot-rho");
            }
            if (!m_ds.m_unresolvedClass) {
                if (start) {
                    AstNode* newp;
                    if (m_ds.m_dotErr) {
                        newp = new AstConst{nodep->fileline(), AstConst::BitFalse{}};
                    } else {
                        newp = nodep->rhsp()->unlinkFrBack();
                    }
                    UINFOTREE(9, newp, "", "dot-out");
                    nodep->replaceWith(newp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                } else {  // Dot midpoint
                    AstNode* newp = nodep->rhsp()->unlinkFrBack();
                    if (m_ds.m_unresolvedCell) {
                        AstCellRef* const crp = new AstCellRef{
                            nodep->fileline(), nodep->name(), nodep->lhsp()->unlinkFrBack(), newp};
                        newp = crp;
                    }
                    nodep->replaceWith(newp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                }
            }
        }
        if (start) {
            m_ds = lastStates;
        } else {
            const bool unresolvedClass = m_ds.m_unresolvedClass;
            m_ds.m_dotp = lastStates.m_dotp;
            m_ds.m_unresolvedClass |= unresolvedClass;
        }
        UINFO(8, indent() << "done " << m_ds.ascii() << " " << nodep);
    }
    void visit(AstDefaultClocking* nodep) override {
        if (VSymEnt* const foundp = m_curSymp->findIdFallback(nodep->name())) {
            if (AstClocking* const clockingp = VN_CAST(foundp->nodep(), Clocking)) {
                clockingp->makeDefault();
                VL_DO_DANGLING(nodep->unlinkFrBack()->deleteTree(), nodep);
            } else {
                nodep->v3error(nodep->prettyNameQ() << " is not a clocking identifier");
            }
        } else {
            nodep->v3error("Can't find definition of clocking: " << nodep->prettyNameQ());
        }
    }
    void visit(AstSenItem* nodep) override {
        LINKDOT_VISIT_START();
        VL_RESTORER(m_inSens);
        m_inSens = true;
        iterateChildren(nodep);
    }
    void visit(AstPatternItem* nodep) override {
        LINKDOT_VISIT_START();
        if (nodep->varrefp()) return;  // only do this mapping once
        // If we have a TEXT token as our key, lookup if it's a LPARAM
        if (AstText* const textp = VN_CAST(nodep->keyp(), Text)) {
            UINFO(9, indent() << "visit " << nodep);
            UINFO(9, indent() << "      " << textp);
            // Lookup
            if (VSymEnt* const foundp = m_curSymp->findIdFallback(textp->text())) {
                if (AstVar* const varp = VN_CAST(foundp->nodep(), Var)) {
                    if (varp->isParam() || varp->isGenVar()) {
                        // Attach found Text reference to PatternItem
                        nodep->varrefp(
                            new AstVarRef{nodep->fileline(),
                                          foundp->imported() ? foundp->classOrPackagep() : nullptr,
                                          varp, VAccess::READ});
                        UINFO(9, indent() << " new " << nodep->varrefp());
                    }
                }
                if (AstEnumItem* const itemp = VN_CAST(foundp->nodep(), EnumItem)) {
                    // Attach enum item value to PatternItem
                    nodep->varrefp(
                        new AstEnumItemRef{nodep->fileline(), itemp, foundp->classOrPackagep()});
                    UINFO(9, indent() << " new " << itemp);
                }
                if (VN_IS(foundp->nodep(), Typedef) || VN_IS(foundp->nodep(), ParamTypeDType)) {
                    // A data type key, unless V3Width finds a structure member of this name
                    textp->replaceWith(new AstRefDType{textp->fileline(), textp->text()});
                    VL_DO_DANGLING(pushDeletep(textp), textp);
                    nodep->isBareTypeKey(true);
                }
            }
        }
        iterateChildren(nodep);
    }
    void visit(AstParseRef* nodep) override {
        if (nodep->user3SetOnce()) return;
        LINKDOT_VISIT_START();
        UINFO(9, indent() << "visit " << nodep);
        UINFO(9, indent() << m_ds.ascii());
        if (m_ds.m_unresolvedClass) return;
        // m_curSymp is symbol table of outer expression
        // m_ds.m_dotSymp is symbol table relative to "."'s above now
        UASSERT_OBJ(m_ds.m_dotSymp, nodep, "nullptr lookup symbol table");
        // Generally resolved during Primary, but might be at param time under AstUnlinkedRef
        UASSERT_OBJ(!m_statep->forScopeCreation(), nodep, "ParseRefs should no longer exist");
        const DotStates lastStates = m_ds;
        const bool start = (m_ds.m_dotPos == DP_NONE);  // Save, as m_dotp will be changed
        bool first = start || m_ds.m_dotPos == DP_FIRST;

        if (start) {
            m_ds.init(m_curSymp);
            // Note m_ds.m_dotp remains nullptr; this is a reference not under a dot
        }
        if (start && m_inSens && nodep->name() == "__024global_clock"
            && !m_curSymp->findIdFallback(nodep->name())) {
            // Not declared in this module: refer to an enclosing instance's, found for each
            // instance as the reference is resolved
            string baddot;
            if (findGlobalClockEventSymp(m_curSymp, baddot)) {
                // Instances may find any global clocking, so each needs its event
                if (!m_globalClockEventsMade) {
                    m_globalClockEventsMade = true;
                    v3Global.rootp()->foreach([](AstClocking* clockingp) {
                        if (clockingp->isGlobal()) clockingp->ensureEventp(true);
                    });
                }
                AstVarXRef* const newp = new AstVarXRef{
                    nodep->fileline(), AstClocking::globalEventName(), "", VAccess::READ};
                nodep->replaceWith(newp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
                iterate(newp);
                m_ds = lastStates;
                return;
            }
        }
        if (nodep->isSuper()) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: super");
            m_ds.m_dotErr = true;
        }
        if (nodep->isThis()) {
            if (m_ds.m_dotPos == DP_PACKAGE) {  // 'local::this' is not followed by a member
                nodep->v3warn(E_UNSUPPORTED, "Unsupported: 'local::this' without member select");
                m_ds.m_dotErr = true;
                return;
            }
            iterateChildren(nodep);
            if (m_statep->forPrimary()) return;  // The class might be parameterized somewhere
            const VSymEnt* classSymp = getThisClassSymp();
            if (!classSymp) {
                nodep->v3error("'this' used outside class (IEEE 1800-2023 8.11)");
                return;
            }
            AstClass* const classp = VN_AS(classSymp->nodep(), Class);
            AstClassRefDType* const dtypep
                = new AstClassRefDType{nodep->fileline(), classp, nullptr};
            AstThisRef* const newp = new AstThisRef{nodep->fileline(), VFlagChildDType{}, dtypep};
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        }
        if (m_ds.m_dotPos == DP_MEMBER && VN_IS(m_ds.m_dotp->lhsp(), LambdaArgRef)
            && nodep->name() == "index") {
            // 'with' statement's 'item.index'
            // m_ds.dotp->lhsp() was checked to know if `index` is directly after lambda arg ref.
            // If not, treat it as normal member select
            iterateChildren(nodep);
            AstLambdaArgRef* const newp = new AstLambdaArgRef{
                nodep->fileline(), m_ds.m_dotp->lhsp()->name() + "__DOT__index", true};
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        } else if (m_ds.m_dotPos == DP_MEMBER
                   && (nodep->name() == "triggered" || nodep->name() == "matched")
                   && VN_IS(m_ds.m_dotp->lhsp(), SchemaRef)
                   && VN_IS(VN_AS(m_ds.m_dotp->lhsp(), SchemaRef)->schemap(), Sequence)) {
            // A sequence instance with arguments
            AstSchemaRef* const refp = VN_AS(m_ds.m_dotp->lhsp()->unlinkFrBack(), SchemaRef);
            replaceSequenceMethod(nodep, refp,
                                  methodContextClock(nodep, VN_AS(refp->schemap(), Sequence)));
        } else if (m_ds.m_dotPos == DP_MEMBER) {
            // Found a Var, everything following is membership.  {scope}.{var}.HERE {member}
            if (m_ds.m_dotErr) {
                nodep->unlinkFrBack();  // Avoid circular node loop on errors
            } else {
                AstNodeExpr* const varEtcp = VN_AS(m_ds.m_dotp->lhsp()->unlinkFrBack(), NodeExpr);
                AstNodeExpr* const newp = new AstMemberRef{nodep->fileline(), varEtcp,  //
                                                           VFlagChildDType{}, nodep->name()};
                nodep->replaceWith(newp);
            }
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else {
            //
            string expectWhat;
            bool allowScope = false;
            bool allowVar = false;
            bool allowFTask = false;
            bool staticAccess = false;
            if (m_ds.m_disablep) {
                allowScope = true;
                allowFTask = true;
                expectWhat = "block/task";
            } else if (m_ds.m_dotPos == DP_PACKAGE) {
                // {package-or-class}::{a}
                AstNodeModule* classOrPackagep = nullptr;
                expectWhat = "scope/variable/func";
                allowScope = true;
                allowVar = true;
                allowFTask = true;
                staticAccess = true;
                UINFO(9, "chk pkg " << m_ds.ascii() << " lhsp=" << m_ds.m_dotp->lhsp());
                UASSERT_OBJ(VN_IS(m_ds.m_dotp->lhsp(), ClassOrPackageRef), m_ds.m_dotp->lhsp(),
                            "Bad package link");
                AstClassOrPackageRef* const cpackagerefp
                    = VN_AS(m_ds.m_dotp->lhsp(), ClassOrPackageRef);
                // A name the scope qualifies is not first looked up in the object of a
                // 'randomize() with' (IEEE 1800-2023 18.7)
                m_randSymp = nullptr;
                if (cpackagerefp->name() == "local::") {
                    first = true;
                } else if (!cpackagerefp->classOrPackageSkipp()) {
                    VSymEnt* const foundp = m_statep->resolveClassOrPackage(
                        m_ds.m_dotSymp, cpackagerefp, true, false, ":: reference");
                    if (!foundp) return;
                    classOrPackagep = cpackagerefp->classOrPackageSkipp();
                    if (classOrPackagep) {
                        m_ds.m_dotSymp = m_statep->getNodeSym(classOrPackagep);
                    } else {
                        m_ds = lastStates;
                        return;
                    }
                } else {
                    classOrPackagep = cpackagerefp->classOrPackageSkipp();
                    UASSERT_OBJ(classOrPackagep, m_ds.m_dotp->lhsp(), "Bad package link");
                    m_ds.m_dotSymp = m_statep->getNodeSym(classOrPackagep);
                }
                m_ds.m_dotPos = DP_SCOPE;
            } else if (m_ds.m_dotPos == DP_SCOPE || m_ds.m_dotPos == DP_FIRST) {
                // {a}.{b}, where {a} maybe a module name
                // or variable, where dotting into structure member
                expectWhat = "scope/variable";
                allowScope = true;
                allowVar = true;
            } else if (m_ds.m_dotPos == DP_NONE) {
                expectWhat = "variable";
                allowVar = true;
            } else if (m_ds.m_dotPos == DP_FINAL) {
                expectWhat = "variable/method";
                allowFTask = true;
                allowVar = true;
            } else {
                UINFO(1, "ds=" << m_ds.ascii());
                nodep->v3fatalSrc("Unhandled DotPosition");
            }
            if (m_ds.m_dotPos == DP_FINAL
                && (nodep->name() == "triggered" || nodep->name() == "matched")) {
                if (AstSequence* const seqp = VN_CAST(m_ds.m_dotSymp->nodep(), Sequence)) {
                    // A sequence without arguments, whose instances on one clock share the
                    // variable
                    AstSenItem* const clockp = methodContextClock(nodep, seqp);
                    // Compare only with the clocks of equal hash
                    std::vector<SequenceMethodVar>& varsr
                        = sequenceMethodVars(nodep, seqp)[V3AssertCommon::clockHash(clockp)];
                    for (const SequenceMethodVar& var : varsr) {
                        ++m_statSeqClockCompares;
                        if (V3AssertCommon::sameClock(var.clockp, clockp)) {
                            replaceWithSequenceMethod(nodep, var.varp);
                            return;
                        }
                    }
                    AstSchemaRef* const refp
                        = new AstSchemaRef{nodep->fileline(), seqp, nullptr, nullptr};
                    varsr.push_back({clockp, replaceSequenceMethod(nodep, refp, clockp)});
                    return;
                }
            }
            // Lookup
            VSymEnt* foundp;
            string baddot;
            VSymEnt* okSymp = nullptr;
            VSymEnt* lookupSymp = m_ds.m_dotSymp;
            // Restricted 'with (id_list)': only id_list names bind into target class.
            if (m_randSymp
                && (!m_currentWithp
                    || (m_currentWithp->nameResolvesToTarget(nodep->name())
                        && !(first && declaredInWith(nodep->name()))))) {
                foundp = m_randSymp->findIdFlat(nodep->name());
                if (foundp && m_currentWithp && m_currentWithp->restricted()) {
                    m_restrictedNamesUsed.insert(nodep->name());
                }
                if (foundp && m_currentWithp && first && !isObjectMember(foundp->nodep())) {
                    // Parameter, type or enum item of the target class: not read through the
                    // object, so look it up as usual, but starting in that class
                    lookupSymp = m_randSymp;
                    foundp = nullptr;
                }
                if (foundp) {
                    if (!start) m_ds.m_dotPos = DP_MEMBER;
                    if (!m_currentWithp) {
                        UASSERT_OBJ(m_randMethodCallp, nodep, "Expected to be under randomize()");
                        // A ParseRef is used here so that the dot RHS gets resolved
                        AstMemberRef* const newp = new AstMemberRef{
                            nodep->fileline(), m_randMethodCallp->fromp()->cloneTree(false),
                            VFlagChildDType{}, nodep->name()};
                        nodep->replaceWith(newp);
                        VL_DO_DANGLING(pushDeletep(nodep), nodep);
                        return;
                    }
                    UINFO(9, indent() << "randomize-with fromSym " << foundp->nodep());
                    AstLambdaArgRef* const lambdaRefp
                        = new AstLambdaArgRef{nodep->fileline(), "__Vrandwith_obj", false};
                    lambdaRefp->randomizeTarget(true);
                    AstMemberRef* newp = new AstMemberRef{nodep->fileline(), lambdaRefp,
                                                          VFlagChildDType{}, nodep->name()};
                    // The base class member wins over a derived member of the same name
                    if (const VSymEnt* const baseSymp
                        = superMemberOfThisRandomize(nodep->name())) {
                        newp->varp(VN_CAST(baseSymp->nodep(), Var));
                    }
                    nodep->replaceWith(newp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    return;
                }
            }
            if (first && m_argDefaultSymp && lookupSymp == m_ds.m_dotSymp
                && m_ds.m_dotSymp == m_curSymp
                && m_argDefaultSymp->findIdFallback(nodep->name())) {
                // An argument's default value is evaluated in the scope containing the
                // subroutine (IEEE 1800-2023 13.5.3). Names only found inside the subroutine,
                // such as its earlier arguments as used by UVM, are still accepted.
                m_ds.m_dotSymp = m_argDefaultSymp;
                lookupSymp = m_argDefaultSymp;
            }
            if (allowScope) {
                foundp = m_statep->findDotted(nodep->fileline(), lookupSymp, nodep->name(), baddot,
                                              okSymp, first);  // Maybe nullptr
            } else if (first) {
                foundp = findIdFallbackSkipBlocks(lookupSymp, nodep->name());
            } else {
                foundp = lookupSymp->findIdFlatOrShadowed(nodep->name());
            }
            if (first) foundp = findDeclaredBefore(foundp, nodep->name());
            // In a generate block, an implicit net is local to the block, even if an enclosing
            // scope declares the name later (IEEE 1800-2023 6.10)
            const AstVar* const laterVarp = foundp && !m_ds.m_dotp && inGenBlockScope()
                                                ? VN_CAST(foundp->nodep(), Var)
                                                : nullptr;
            if (laterVarp && !laterVarp->isParam()
                && m_statep->implicitOk(m_genBlockp, nodep->name())
                && m_curSymp->isEnclosedBy(foundp->parentp(), m_modSymp)
                && nodep->fileline()->tokenNum() < laterVarp->fileline()->tokenNum()) {
                foundp = nullptr;
            }
            if (!foundp && m_ds.m_dotp && isDotThisReference(m_ds.m_dotp)) {
                const AstClass* const classp = VN_CAST(m_ds.m_dotSymp->nodep(), Class);
                if (classp && classp->isCovergroup() && classp->covergroupEnclosingClassp()) {
                    VSymEnt* const enclosingClassSymp
                        = m_statep->getNodeSym(classp->covergroupEnclosingClassp());
                    foundp = enclosingClassSymp->findIdFallback(nodep->name());
                    if (foundp) m_ds.m_dotSymp = enclosingClassSymp;
                }
            }
            // If not found in modport, check interface fallback for parameters, types, and
            // enum names. These are always visible through a modport (IEEE 1800-2023 25.5).
            // This mirrors the VarXRef modport parameter fallback in visit(AstVarXRef).
            if (!foundp && m_ds.m_dotConnModport) {
                foundp = connModportUnlisted(nodep, m_ds.m_dotSymp);
            }
            if (!foundp && VN_IS(m_ds.m_dotSymp->nodep(), Modport)
                && m_ds.m_dotSymp->fallbackp()) {
                VSymEnt* const ifaceFallbackp = m_ds.m_dotSymp->fallbackp();
                VSymEnt* const ifaceFoundp = ifaceFallbackp->findIdFlat(nodep->name());
                if (ifaceFoundp) {
                    if (const AstVar* const varp = VN_CAST(ifaceFoundp->nodep(), Var)) {
                        if (varp->isParam()) foundp = ifaceFoundp;
                    } else if (VN_IS(ifaceFoundp->nodep(), EnumItem)) {
                        foundp = ifaceFoundp;
                    } else if (VN_IS(ifaceFoundp->nodep(), Typedef)
                               || VN_IS(ifaceFoundp->nodep(), ParamTypeDType)
                               || VN_IS(ifaceFoundp->nodep(), Class)) {
                        // Redirect dotSymp to the interface cell so that downstream
                        // typedef/ParamTypeDType handlers see the correct context
                        // (ifaceFinalSegmentAllowed checks for Cell->Iface).
                        m_ds.m_dotSymp = ifaceFallbackp;
                        foundp = ifaceFoundp;
                    }
                }
            }
            // When flat lookup in modport fails, provide dotSymp for error diagnostics
            // so the "Known scopes under..." hint appears (restores pre-routing behavior)
            if (!foundp && !okSymp && VN_IS(m_ds.m_dotSymp->nodep(), Modport)) {
                okSymp = m_ds.m_dotSymp;
            }
            if (foundp) {
                UINFO(9, indent() << "found=se" << cvtToHex(foundp) << "  exp=" << expectWhat
                                  << "  n=" << foundp->nodep());
                if (first) checkWildcardImportRef(nodep, foundp);
            }
            // Rest of a path resolved after V3Param, see below
            if (m_ds.m_unresolvedDeferred) foundp = nullptr;
            // What fell out?
            bool ok = false;
            // Special case: waiting on clocking event
            if (m_inSens && foundp && m_ds.m_dotPos != DP_SCOPE && m_ds.m_dotPos != DP_FIRST) {
                if (AstClocking* const clockingp = sensClockingp(foundp->nodep())) {
                    foundp = getCreateClockingEventSymEnt(clockingp);
                }
            }
            if (!foundp) {
            } else if (VN_IS(foundp->nodep(), Cell) || VN_IS(foundp->nodep(), NodeBlock)
                       || VN_IS(foundp->nodep(), GenBlock)
                       || VN_IS(foundp->nodep(), Netlist)  // for $root
                       || VN_IS(foundp->nodep(), Module)) {  // if top
                if (allowScope) {
                    ok = true;
                    // Like a task used as scope (see below), a block in one is not in the text,
                    // unlike an instance found above it. Only such a task leaves no text before a
                    // later component: 'pkg::' and 'Cls::' also leave none, but no block follows
                    // them but through a task, and what follows 'local::' is first.
                    if (first || m_ds.m_dotPos != DP_SCOPE || !m_ds.m_dotText.empty()
                        || !VN_IS(foundp->nodep(), NodeBlock)) {
                        m_ds.m_dotText = VString::dot(m_ds.m_dotText, ".", nodep->name());
                    }
                    m_ds.m_dotSymp = foundp;
                    m_ds.m_dotIfaceVarp = nullptr;
                    m_ds.m_dotPos = DP_SCOPE;
                    if (m_ds.m_disablep && VN_IS(foundp->nodep(), NodeBlock)) {
                        // Possibly it is not the final link. If we are under dot and not in its
                        // last component, `targetp()` field will be overwritten by next components
                        m_ds.m_disablep->targetp(foundp->nodep());
                    }
                    if (const AstGenBlock* const blkp = VN_CAST(foundp->nodep(), GenBlock)) {
                        m_ds.m_genBlk = true;
                        // A generate-case block's parent is the GenCaseItem, not the GenCase
                        if (VN_IS(blkp->backp(), GenIf) || VN_IS(blkp->backp(), GenCaseItem)) {
                            m_ds.m_genIfBlk = true;
                        }
                        if (m_ds.m_disablep) {
                            m_ds.m_disablep->v3warn(
                                E_UNSUPPORTED,
                                "Unsupported: Generate block referenced by disable");
                        }
                    }
                    // Upper AstDot visitor will handle it from here
                } else if (VN_IS(foundp->nodep(), Cell) && allowVar) {
                    AstCell* const cellp = VN_AS(foundp->nodep(), Cell);
                    if (VN_IS(cellp->modp(), Iface)) {
                        // Interfaces can be referenced like a variable for interconnect
                        VSymEnt* const cellEntp = m_statep->getNodeSym(cellp);
                        UASSERT_OBJ(cellEntp, nodep, "No interface sym entry");
                        VSymEnt* const parentEntp
                            = cellEntp->parentp();  // Container of the var; probably a module or
                                                    // generate begin
                        AstVar* const ifaceRefVarp
                            = findIfaceTopVarp(nodep, parentEntp, nodep->name());
                        //
                        ok = true;
                        m_ds.m_dotSymp = foundp;
                        m_ds.m_dotPos = DP_SCOPE;
                        UINFO(9, indent() << " cell -> iface varref " << foundp->nodep());
                        AstNodeExpr* newp;
                        if (m_ds.m_dotText != "") {
                            newp = newIfaceXRef(nodep->fileline(), ifaceRefVarp, m_ds.m_dotText);
                            if (m_ds.m_unresolvedCell && m_ds.m_unlinkedScopep) {
                                newp = new AstUnlinkedRef{nodep->fileline(), newp, newp->name(),
                                                          m_ds.m_unlinkedScopep->unlinkFrBack()};
                                m_ds.m_unlinkedScopep = nullptr;
                                m_ds.m_unresolvedCell = false;
                                m_ds.m_dotText = "";
                            }
                        } else {
                            AstVarRef* const refp
                                = new AstVarRef{nodep->fileline(), ifaceRefVarp, VAccess::READ};
                            newp = refp;
                        }
                        nodep->replaceWith(newp);
                        VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    } else if (VN_IS(cellp->modp(), NotFoundModule)) {
                        cellp->modNameFileline()->v3error("Cannot find file containing interface: "
                                                          << cellp->modp()->prettyNameQ());
                    }
                }
            } else if (allowScope && !allowFTask && VN_IS(foundp->nodep(), NodeFTask)) {
                // Function/task used as scope for static variable access (IEEE std 1800-2017 6.21)
                // Don't set m_dotText so the static variable resolves as a VarRef rather than
                // VarXRef. This is so that V3Begin won't move it out of the function/task's scope.
                // If already hierarchical, keep the function/task in the VarXRef's path, which
                // V3Begin adjusts when it moves the variable.
                if (m_ds.m_dotText != "") {
                    m_ds.m_dotText = VString::dot(m_ds.m_dotText, ".", nodep->name());
                }
                ok = true;
                m_ds.m_dotSymp = foundp;
                m_ds.m_dotPos = DP_SCOPE;
            } else if (allowFTask
                       && (VN_IS(foundp->nodep(), NodeFTask)
                           || VN_IS(foundp->nodep(), NodeSchema))) {
                AstNodeFTaskRef* taskrefp;
                if (VN_IS(foundp->nodep(), Task)) {
                    taskrefp = new AstTaskRef{nodep->fileline(), nodep->name()};
                } else {
                    taskrefp = new AstFuncRef{nodep->fileline(), nodep->name()};
                }
                taskrefp->noParens(true);
                nodep->replaceWith(taskrefp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
                m_ds = lastStates;
                return;
            } else if (AstVar* const varp = foundToVarp(foundp, nodep)) {
                // Preserve explicit 'this' references to members inherited from
                // generic classes until after specialization.
                if (m_statep->forPrimary() && m_ds.m_dotp && isDotThisReference(m_ds.m_dotp)
                    && foundp->classOrPackagep() != m_modp
                    && VN_IS(foundp->classOrPackagep(), Class)
                    && foundp->classOrPackagep()->hasGParam()) {
                    m_ds.m_unresolvedClass = true;
                    return;
                }
                AstIfaceRefDType* const ifacerefp
                    = LinkDotState::ifaceRefFromArray(varp->subDTypep());
                if (varp->isIfaceRef() && m_genericIfaceModule
                    && VN_IS(varp->childDTypep(), IfaceGenericDType) && !start) {
                    // Defer only dotted member access ('d.PARAM'), as V3Param must specialize
                    // first; a standalone ref ('.x(d)') resolves via allowVar below now
                    ok = true;
                    m_ds.m_unresolvedGenericIface = true;
                } else if (ifacerefp && varp->isIfaceRef()) {
                    UASSERT_OBJ(ifacerefp->ifaceViaCellp(), ifacerefp, "Unlinked interface");
                    // Really this is a scope reference into an interface
                    UINFO(9, indent() << "varref-ifaceref " << m_ds.m_dotText << "  " << nodep);
                    // After a dotted prefix, reference the variable relative to that prefix
                    AstNodeExpr* newp;
                    if (m_ds.m_dotText.empty()) {
                        newp = new AstVarRef{nodep->fileline(), varp, VAccess::READ};
                    } else {
                        AstVarXRef* const xrefp = new AstVarXRef{nodep->fileline(), varp,
                                                                 m_ds.m_dotText, VAccess::READ};
                        xrefp->containsGenBlock(m_ds.m_genBlk);
                        xrefp->viaInstance(outsideModule(foundp));
                        newp = xrefp;
                        // Through an instance array, as the last name, link after V3Param
                        if (m_ds.m_unresolvedCell && m_ds.m_dotPos == DP_FINAL
                            && m_ds.m_unlinkedScopep) {
                            newp = new AstUnlinkedRef{nodep->fileline(), newp, newp->name(),
                                                      m_ds.m_unlinkedScopep->unlinkFrBack()};
                            m_ds.m_unlinkedScopep = nullptr;
                            m_ds.m_unresolvedCell = false;
                        }
                    }
                    m_ds.m_dotText = VString::dot(m_ds.m_dotText, ".", nodep->name());
                    // If modport specified, use modport symbol table for lookup of virtual ports
                    if (ifacerefp->modportp() && m_statep->existsNodeSym(ifacerefp->modportp())) {
                        m_ds.m_dotSymp = m_statep->getNodeSym(ifacerefp->modportp());
                        m_ds.m_dotIfaceVarp = nullptr;
                        m_ds.m_dotConnModport = ifacerefp->connModport();
                    } else {
                        m_ds.m_dotSymp = m_statep->getNodeSym(ifacerefp->ifaceViaCellp());
                        m_ds.m_dotIfaceVarp = varp;
                    }
                    m_ds.m_dotPos = DP_SCOPE;
                    ok = true;
                    nodep->replaceWith(newp);

                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                } else if (allowVar) {
                    VSymEnt* scopeSymp = m_ds.m_dotSymp;
                    while (VN_IS(scopeSymp->nodep(), NodeBlock)) scopeSymp = scopeSymp->parentp();
                    if (!first
                        && (VN_IS(scopeSymp->nodep(), Property)
                            || VN_IS(scopeSymp->nodep(), Sequence))) {
                        // Items of a sequence or property are not visible outside of it
                        if (varp->isIO()) {
                            nodep->v3error("Hierarchical reference to "
                                           << varp->prettyNameQ()
                                           << ", a formal argument of a sequence or property");
                        } else {
                            nodep->v3error("Hierarchical reference to "
                                           << varp->prettyNameQ()
                                           << ", a local variable of a sequence or property"
                                              " (IEEE 1800-2023 16.10)");
                        }
                        // No second error on the dotted path; the reference becomes a constant
                        m_ds.m_dotText = "";
                        m_ds.m_dotErr = true;
                    }
                    // Ports of a static task/function are static (IEEE 1800-2023 13.3.1), but
                    // V3LinkParse marks them automatic, as normally not needed after the call.
                    // A hierarchical reference needs them kept, but a reference argument can't be.
                    const AstNodeFTask* const dotFtaskp
                        = VN_CAST(m_ds.m_dotSymp->nodep(), NodeFTask);
                    if (!first && dotFtaskp && dotFtaskp->lifetime().isStatic() && varp->isIO()
                        && !varp->isAnyRef()) {
                        varp->lifetime(VLifetime::STATIC_IMPLICIT);
                    }
                    AstNode* newp;
                    if (m_ds.m_dotText != "") {
                        AstVarXRef* const refp
                            = new AstVarXRef{nodep->fileline(), nodep->name(), m_ds.m_dotText,
                                             VAccess::READ};  // lvalue'ness computed later
                        refp->varp(varp);
                        // Not linked again after V3LinkLValue, so that reports writing it
                        if (const AstModportVarRef* const mvarp
                            = VN_CAST(foundp->nodep(), ModportVarRef)) {
                            if (m_statep->forParamed() && mvarp->direction().isReadOnly()) {
                                refp->readOnlyModport(true);
                                refp->connModport(m_ds.m_dotConnModport);
                            }
                        }
                        refp->containsGenBlock(m_ds.m_genBlk);
                        refp->viaInstance(outsideModule(foundp));
                        m_ds.m_dotText = "";
                        if (m_ds.m_unresolvedCell && m_ds.m_unlinkedScopep) {
                            const string dotted = refp->dotted();
                            const size_t pos = dotted.find("__BRA__??__KET__");
                            // Arrays of interfaces all have the same parameters, which the
                            // array, a variable, gives. But a path through a generate block may
                            // select a loop block instance, and an arrayed module instance is
                            // named only per element, once V3Param expands it.
                            const AstNode* const dotScopep = m_ds.m_dotSymp->nodep();
                            const AstCell* const dotCellp = VN_CAST(dotScopep, Cell);
                            const bool ifaceArray
                                = VN_IS(dotScopep, Modport)
                                  || (dotCellp && VN_IS(dotCellp->modp(), Iface));
                            if (pos != string::npos && varp->isParam() && !m_ds.m_genBlk
                                && ifaceArray && VN_IS(m_ds.m_unlinkedScopep, CellArrayRef)) {
                                refp->dotted(dotted.substr(0, pos));
                                newp = refp;
                            } else {
                                UINFO(9, indent() << "deferring until post-V3Param: " << refp);
                                newp = new AstUnlinkedRef{nodep->fileline(), refp, refp->name(),
                                                          m_ds.m_unlinkedScopep->unlinkFrBack()};
                                m_ds.m_unlinkedScopep = nullptr;
                                m_ds.m_unresolvedCell = false;
                            }
                        } else {
                            newp = refp;
                        }
                    } else {
                        if (staticAccess && !varp->lifetime().isStatic()) {
                            // TODO bug4077
                            // nodep->v3error("Static access to non-static member variable "
                            //                << varp->prettyNameQ() << endl);
                        }
                        // A bind's references are written outside the module they resolve in.
                        // A temporary, e.g. a clocking event, has no declaration in the source.
                        if (start && !foundp->imported() && !VN_IS(m_modp, Class)
                            && !varp->isTemp()
                            && nodep->fileline()->tokenNum() > m_modp->fileline()->tokenNum()
                            && nodep->fileline()->tokenNum() < varp->fileline()->tokenNum()) {
                            nodep->v3warn(
                                USEBEFOREDECL,
                                "Reference to "
                                    << (varp->isParam() ? "parameter " : "signal ")
                                    << nodep->prettyNameQ()
                                    << " before its declaration (IEEE 1800-2023 "
                                    << (varp->isParam() ? "6.20.1" : "6.5") << ")\n"
                                    << nodep->warnMore()
                                    << "... Suggest move the declaration before the reference\n"
                                    << nodep->warnContextPrimary() << '\n'
                                    << varp->warnOther() << "... Location of declaration\n"
                                    << varp->warnContextSecondary());
                        }
                        AstVarRef* const refp = new AstVarRef{
                            nodep->fileline(), varp, VAccess::READ};  // lvalue'ness computed later
                        refp->classOrPackagep(foundp->classOrPackagep());
                        newp = refp;
                    }
                    UINFO(9, indent() << "new " << newp);
                    nodep->replaceWith(newp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    m_ds.m_dotPos = DP_MEMBER;
                    ok = true;
                }
            } else if (const AstModport* const modportp = VN_CAST(foundp->nodep(), Modport)) {
                // A scope reference into an interface's modport (not
                // necessarily at a pin connection)
                UINFO(9, indent() << "cell-ref-to-modport " << m_ds.m_dotText << "  " << nodep);
                UINFO(9, indent() << "unlinked " << m_ds.m_unlinkedScopep);
                UINFO(9,
                      indent() << "dotSymp " << m_ds.m_dotSymp << " " << m_ds.m_dotSymp->nodep());
                // Iface was the previously dotted component
                AstVar* const ifaceRefVarp = resolveModportIfaceVarp(nodep);
                if (!ifaceRefVarp) {
                    nodep->v3error("Modport not referenced as <interface>."
                                   << modportp->prettyNameQ());
                } else {
                    if (m_pinp && m_pinp->exprp() == m_ds.m_dotp) {
                        m_pinp->modportName(modportp->name());
                        checkPinModport(nodep, modportp);
                    }
                    // Nested cell (e.g. 'o.l.mp'): reference ifaceRefVarp via the prefix
                    // Modports only legal under `interface` so can just look back one dot
                    const size_t cellPos = m_ds.m_dotText.rfind('.');
                    const string cellScope
                        = cellPos == string::npos ? "" : m_ds.m_dotText.substr(0, cellPos);
                    ok = true;
                    m_ds.m_dotText = VString::dot(m_ds.m_dotText, ".", nodep->name());
                    m_ds.m_dotSymp = foundp;
                    m_ds.m_dotIfaceVarp = nullptr;
                    m_ds.m_dotPos = DP_SCOPE;
                    UINFO(9, indent() << "modport -> iface varref " << foundp->nodep());
                    // The modport name is kept only on a pin connection.
                    AstNodeExpr* newp;
                    if (cellScope.empty()) {
                        newp = new AstVarRef{nodep->fileline(), ifaceRefVarp, VAccess::READ};
                    } else {
                        newp = newIfaceXRef(nodep->fileline(), ifaceRefVarp, cellScope);
                    }

                    AstNode* scopep = m_ds.m_unlinkedScopep;
                    // In 'x.iface[i].modport' only the last component is unresolved when the
                    // hierarchical reference to 'iface' has no instance index placeholder
                    const AstVarXRef* const xrefp = VN_CAST(newp, VarXRef);
                    if (xrefp && xrefp->dotted().find("__BRA__??__KET__") == string::npos) {
                        if (const AstCellRef* const crefp = VN_CAST(scopep, CellRef)) {
                            scopep = crefp->exprp();
                        }
                    }
                    AstCellArrayRef* const cellarrayrefp = VN_CAST(scopep, CellArrayRef);
                    // Only a terminal modport denotes an interface value needing SelBit.
                    // Otherwise this ParseRef is the RHS of a nested AstDot, so the enclosing
                    // AstDot must visit another ParseRef or FTaskRef before restoring DotStates.
                    // That final reference consumes CellArrayRef by constructing AstUnlinkedRef;
                    // V3Param then resolves its array index.
                    if (cellarrayrefp && lastStates.m_dotPos == DP_FINAL) {
                        // iface[i][j].modport became CellArrayRef(iface, i, j)
                        // Convert back to SelBit(SelBit(iface, i), j)
                        UINFO(9, indent() << "Array modport to SelBit " << cellarrayrefp);
                        while (AstNodeExpr* const selp = cellarrayrefp->selp()) {
                            newp = new AstSelBit{cellarrayrefp->fileline(), newp,
                                                 selp->unlinkFrBack()};
                            newp->user3(true);  // Don't process again
                        }
                        VL_DO_DANGLING2(pushDeletep(m_ds.m_unlinkedScopep->unlinkFrBack()), scopep,
                                        cellarrayrefp);
                        m_ds.m_unlinkedScopep = nullptr;
                    } else if (m_ds.m_unresolvedCell && m_ds.m_unlinkedScopep
                               && lastStates.m_dotPos == DP_FINAL) {
                        newp = new AstUnlinkedRef{nodep->fileline(), newp, newp->name(),
                                                  m_ds.m_unlinkedScopep->unlinkFrBack()};
                        m_ds.m_unlinkedScopep = nullptr;
                        m_ds.m_unresolvedCell = false;
                    }
                    nodep->replaceWith(newp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                }
            } else if (AstConstraint* const defp = VN_CAST(foundp->nodep(), Constraint)) {
                AstNode* const newp = new AstConstraintRef{nodep->fileline(), nullptr, defp};
                nodep->replaceWith(newp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
                ok = true;
                m_ds.m_dotPos = DP_MEMBER;
                m_ds.m_dotText = "";
            } else if (AstClass* const defp = VN_CAST(foundp->nodep(), Class)) {
                if (allowVar) {
                    if (m_ds.m_dotPos == DP_SCOPE && !staticAccess) {
                        // Continue hierarchical lookup in the class scope, keeping the cell
                        // path so V3Param can relink members to the cell's specialization
                        m_ds.m_dotSymp = foundp;
                        if (!m_ds.m_dotText.empty()) {
                            m_ds.m_dotText = VString::dot(m_ds.m_dotText, ".", nodep->name());
                        }
                    } else if (AstTypedef* const typedefp = ifaceClassTypedef(defp)) {
                        AstRefDType* const newp
                            = new AstRefDType{nodep->fileline(), typedefp->name()};
                        newp->typedefp(typedefp);
                        V3LinkDotIfaceCapture::captureTypedefContext(
                            newp, "class", static_cast<int>(m_ds.m_dotPos), m_ds.m_dotText,
                            m_ds.m_unlinkedScopep, m_ds.m_dotSymp, m_modp,
                            [this]() { return indent(); });
                        replaceWithCheckBreak(nodep, newp);
                        VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    } else {
                        AstRefDType* const newp
                            = new AstRefDType{nodep->fileline(), nodep->name()};
                        replaceWithCheckBreak(nodep, newp);
                        VL_DO_DANGLING(pushDeletep(nodep), nodep);
                        m_ds.m_dotText = "";
                    }
                    ok = true;
                }
            } else if (AstMemberDType* const defp = VN_CAST(foundp->nodep(), MemberDType)) {
                if (allowVar) {
                    checkMemberDeclOrder(nodep, defp);
                    AstRefDType* const refp = new AstRefDType{nodep->fileline(), nodep->name()};
                    refp->refDTypep(defp);
                    replaceWithCheckBreak(nodep, refp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    ok = true;
                    m_ds.m_dotText = "";
                }
            } else if (AstEnumItem* const valuep = VN_CAST(foundp->nodep(), EnumItem)) {
                if (allowVar) {
                    AstEnumItemRef* const refp
                        = new AstEnumItemRef{nodep->fileline(), valuep, foundp->classOrPackagep()};
                    AstNode* newp = refp;
                    // Hierarchical reference, relinked after V3Param as the referenced
                    // module may be specialized, similar to AstVarXRef
                    refp->dotted(m_ds.m_dotText);
                    refp->containsGenBlock(m_ds.m_genBlk);
                    if (m_ds.m_unresolvedCell && m_ds.m_unlinkedScopep) {
                        UINFO(9, indent() << "deferring until post-V3Param: " << refp);
                        newp = new AstUnlinkedRef{nodep->fileline(), refp, refp->name(),
                                                  m_ds.m_unlinkedScopep->unlinkFrBack()};
                        m_ds.m_unlinkedScopep = nullptr;
                        m_ds.m_unresolvedCell = false;
                    }
                    nodep->replaceWith(newp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    ok = true;
                    m_ds.m_dotText = "";
                }
            } else if (const AstLambdaArgRef* const argrefp
                       = VN_CAST(foundp->nodep(), LambdaArgRef)) {
                if (allowVar) {
                    AstNode* const newp
                        = new AstLambdaArgRef{nodep->fileline(), argrefp->name(), false};
                    nodep->replaceWith(newp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    ok = true;
                    m_ds.m_dotPos = DP_MEMBER;
                    m_ds.m_dotText = "";
                }
            } else if (VN_IS(foundp->nodep(), Clocking)) {
                m_ds.m_dotSymp = foundp;
                if (m_ds.m_dotText != "") m_ds.m_dotText += "." + nodep->name();
                ok = m_ds.m_dotPos == DP_SCOPE || m_ds.m_dotPos == DP_FIRST;
            } else if (const AstModportClockingRef* const clockingRefp
                       = VN_CAST(foundp->nodep(), ModportClockingRef)) {
                // Clocking block accessed through a modport - redirect to actual clocking
                m_ds.m_dotSymp = m_statep->getNodeSym(clockingRefp->clockingp());
                if (m_ds.m_dotText != "") m_ds.m_dotText += "." + nodep->name();
                ok = m_ds.m_dotPos == DP_SCOPE || m_ds.m_dotPos == DP_FIRST;
            } else if (const AstNodeFTask* const ftaskp = VN_CAST(foundp->nodep(), NodeFTask)) {
                if (!ftaskp->isFunction() || ftaskp->classMethod()) {
                    ok = m_ds.m_dotPos == DP_NONE;
                    if (ok) {
                        // The condition is true for tasks
                        // and void functions.
                        // In these cases, the parentheses may be skipped.
                        // Also SV class methods can be called without parens
                        AstFuncRef* const funcRefp
                            = new AstFuncRef{nodep->fileline(), nodep->name()};
                        nodep->replaceWith(funcRefp);
                        VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    }
                }
            } else if (AstNodeSchema* const schemap = VN_CAST(foundp->nodep(), NodeSchema)) {
                ok = m_ds.m_dotPos == DP_NONE;
                if (ok) {
                    // Reference without parentheses
                    nodep->replaceWith(new AstSchemaRef{nodep->fileline(), schemap,
                                                        foundp->classOrPackagep(), nullptr});
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                } else if (allowScope && !allowFTask) {
                    // Used as a scope, e.g. for a sequence's 'triggered' method, or a reference
                    // to one of its items, which is reported below
                    ok = true;
                    m_ds.m_dotSymp = foundp;
                    m_ds.m_dotPos = DP_SCOPE;
                }
            } else if (AstTypedef* const defp = VN_CAST(foundp->nodep(), Typedef)) {
                const bool ifaceFinalSegmentAllowed
                    = (m_ds.m_dotPos == DP_FINAL) && m_ds.m_dotSymp
                      && (VN_IS(m_ds.m_dotSymp->nodep(), Modport)
                          || (VN_IS(m_ds.m_dotSymp->nodep(), Cell)
                              && VN_CAST(m_ds.m_dotSymp->nodep(), Cell)->modp()
                              && VN_IS(VN_CAST(m_ds.m_dotSymp->nodep(), Cell)->modp(), Iface)));
                // Allow interface typedef references even without IfaceCapture
                // The dependency graph handles resolution when IfaceCapture is disabled
                ok = (m_ds.m_dotPos == DP_NONE || m_ds.m_dotPos == DP_SCOPE
                      || ifaceFinalSegmentAllowed);
                if (ifaceFinalSegmentAllowed) {
                    UINFO(9, indent() << "allow final-segment typedef name="
                                      << nodep->prettyNameQ() << " dotText='" << m_ds.m_dotText
                                      << "' dotSym=" << m_ds.m_dotSymp);
                }
                if (ok) {
                    AstRefDType* const refp = new AstRefDType{nodep->fileline(), nodep->name()};
                    // Don't check if typedef is to a <type T>::<reference> as might not be
                    // resolved yet
                    if (m_ds.m_dotPos == DP_NONE) checkDeclOrder(nodep, defp);
                    refp->typedefp(defp);

                    V3LinkDotIfaceCapture::captureTypedefContext(
                        refp, "typedef", static_cast<int>(m_ds.m_dotPos), m_ds.m_dotText,
                        m_ds.m_unlinkedScopep, m_ds.m_dotSymp, m_modp,
                        [this]() { return indent(); });

                    if (VN_IS(nodep->backp(), SelExtract)) {
                        m_packedArrayDtp = refp;
                    } else {
                        replaceWithCheckBreak(nodep, refp);
                        VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    }
                }
            } else if (AstParamTypeDType* const defp = VN_CAST(foundp->nodep(), ParamTypeDType)) {
                ok = (m_ds.m_dotPos == DP_NONE || m_ds.m_dotPos == DP_SCOPE
                      || m_ds.m_dotPos == DP_FINAL);
                if (ok) {
                    AstRefDType* const refp = new AstRefDType{nodep->fileline(), nodep->name()};
                    refp->refDTypep(defp);

                    V3LinkDotIfaceCapture::captureTypedefContext(
                        refp, "paramtype", static_cast<int>(m_ds.m_dotPos), m_ds.m_dotText,
                        m_ds.m_unlinkedScopep, m_ds.m_dotSymp, m_modp,
                        [this]() { return indent(); });

                    if (VN_IS(nodep->backp(), SelExtract)) {
                        m_packedArrayDtp = refp;
                    } else {
                        replaceWithCheckBreak(nodep, refp);
                        VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    }
                }
            }
            if (!ok) {
                if (m_insideClassExtParam) {
                    // Don't throw error if the reference is inside a class that extends a param,
                    // because some members can't be linked in such a case. m_insideClassExtParam
                    // may be true only in the first stage of linking.
                    // Mark that the Dot statement can't be resolved.
                    m_ds.m_unresolvedClass = true;
                    // If the symbol was a scope name, it would be resolved.
                    m_ds.m_dotPos = DP_MEMBER;
                } else if (m_statep->forPrimary() && m_ds.m_dotp && !foundp
                           && !m_ds.m_unresolvedDeferred && m_ds.m_dotIfaceVarp
                           && modportPortName(m_ds.m_dotIfaceVarp, nodep->name())) {
                    // A port of a modport the connection of the interface port may name: resolve
                    // the VarXRef after V3Param, and what follows as members of its variable
                    UINFO(9, indent() << "deferring until post-V3Param: " << nodep);
                    AstVarXRef* const refp = new AstVarXRef{nodep->fileline(), nodep->name(),
                                                            m_ds.m_dotText, VAccess::READ};
                    refp->user3(true);  // Don't resolve now
                    nodep->replaceWith(refp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    if (m_ds.m_dotPos != DP_FINAL) m_ds.m_dotPos = DP_MEMBER;
                    m_ds.m_dotText = "";
                } else if (m_ds.m_unresolvedDeferred
                           || (m_statep->forPrimary() && m_ds.m_dotp && !foundp
                               && resolveAfterParam() && !m_ds.m_disablep
                               && !VN_IS(m_ds.m_dotSymp->nodep(), Class)
                               && !VN_IS(m_ds.m_dotSymp->nodep(), Package))) {
                    // A path from a generate block, other than a disable target or into a class
                    // or package: resolve the VarXRef after V3Param
                    UINFO(9, indent() << "deferring until post-V3Param: " << nodep);
                    m_ds.m_unresolvedDeferred = true;
                    if (m_ds.m_dotPos == DP_FINAL) {
                        AstVarXRef* const refp = new AstVarXRef{nodep->fileline(), nodep->name(),
                                                                m_ds.m_dotText, VAccess::READ};
                        refp->user3(true);  // Don't resolve now
                        nodep->replaceWith(refp);
                        VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    } else {
                        m_ds.m_dotText = VString::dot(m_ds.m_dotText, ".", nodep->name());
                    }
                } else {
                    // Cells/interfaces can't be implicit
                    const bool checkImplicit
                        = (!m_ds.m_dotp && m_ds.m_dotText == "" && !m_ds.m_disablep && !foundp);
                    VSymEnt* const implicitSymp
                        = checkImplicit ? implicitScopeSymp(nodep) : nullptr;
                    const bool err = !implicitSymp;
                    if (err) {
                        if (foundp) {
                            nodep->v3error("Found definition of '"
                                           << m_ds.m_dotText << (m_ds.m_dotText == "" ? "" : ".")
                                           << nodep->prettyName() << "'" << " as a "
                                           << foundp->nodep()->typeName() << " but expected a "
                                           << expectWhat);
                        } else if (m_ds.m_dotp && unelaborated()) {
                            // Removed instead
                        } else if (m_ds.m_dotText == "") {
                            UINFO(1, "   ErrParseRef curSymp=se" << cvtToHex(m_curSymp)
                                                                 << " ds=" << m_ds.ascii());
                            const string suggest = m_statep->suggestSymFallback(
                                m_ds.m_dotSymp, nodep->name(), VNodeMatcher{});
                            nodep->v3error(
                                "Can't find definition of "
                                << expectWhat << ": " << nodep->prettyNameQ() << '\n'
                                << (suggest.empty() ? "" : nodep->warnMore() + suggest));
                        } else {
                            nodep->v3error(
                                "Can't find definition of "
                                << (!baddot.empty() ? AstNode::prettyNameQ(baddot)
                                                    : nodep->prettyNameQ())
                                << " in dotted " << expectWhat << ": '"
                                << m_ds.m_dotText + "." + nodep->prettyName() << "'\n"
                                << nodep->warnContextPrimary()
                                << (okSymp ? okSymp->cellErrorScopes(
                                                 nodep, AstNode::prettyName(m_ds.m_dotText))
                                           : ""));
                        }
                        m_ds.m_dotErr = true;
                    }
                    if (checkImplicit) {
                        // Create if implicit, and also if error (so only complain once)
                        // Else if a scope is allowed, making a signal won't help error cascade
                        AstVar* const varp
                            = createImplicitVar(implicitSymp ? implicitSymp : m_modSymp, nodep,
                                                m_modp, m_modSymp, err);
                        AstVarRef* const newp
                            = new AstVarRef{nodep->fileline(), varp, VAccess::READ};
                        nodep->replaceWith(newp);
                        VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    }
                }
            }
        }
        if (start) m_ds = lastStates;
    }
    void visit(AstClassOrPackageRef* nodep) override {
        // Class: Recurse inside or cleanup not founds
        // checkNoDot not appropriate, can be under a dot
        LINKDOT_VISIT_START();
        UINFO(8, indent() << "visit " << nodep);
        UINFO(9, indent() << m_ds.ascii());
        // After an error V3Param may leave class references parameterized, such as in the
        // templates it keeps; compilation aborts after this pass
        if (!m_statep->forPrimary() && nodep->paramsp() && V3Error::errorCount()) {
            m_ds.m_dotErr = true;
            return;
        }
        VL_RESTORER_CLEAR(m_usedPins);
        UASSERT_OBJ(m_statep->forPrimary() || !nodep->paramsp(), nodep,
                    "class reference parameter not removed by V3Param");

        if (!nodep->classOrPackageSkipp() && !nodep->classOrPackageNodep()
            && nodep->name() != "local::") {
            const bool defer
                = m_statep->forPrimary() && (m_ds.m_unresolvedClass || m_insideClassExtParam);
            const AstRefDType* const refDTypep = VN_CAST(nodep->backp(), RefDType);
            const bool deferOuter = m_statep->forPrimary() && !nodep->paramsp() && refDTypep;
            // V3Param needs the qualifier of a specialization, e.g. 'X' in 'X::cls#(1)', so it
            // is resolved now, and checked against the base classes once they are specialized
            const bool specialization
                = m_statep->forPrimary() && !nodep->paramsp()
                  && (refDTypep ? refDTypep->paramsp() != nullptr : m_paramedScopeLhsp == nodep);
            bool hidable = false;
            const VSymEnt* const foundp = m_statep->resolveClassOrPackage(
                m_ds.m_dotSymp, nodep, m_ds.m_dotPos != DP_PACKAGE, false, ":: reference", defer,
                deferOuter || specialization ? &m_extendsParam : nullptr,
                specialization ? &hidable : nullptr, deferOuter);
            if (hidable) recordHidableScope(nodep, m_ds.m_dotSymp, foundp, deferOuter);
            if (!foundp && (defer || deferOuter)) m_ds.m_unresolvedClass = true;
        }
        AstTypedef* const tdefp = VN_CAST(nodep->classOrPackageNodep(), Typedef);
        if (tdefp && (tdefp->isHideLocal() || tdefp->isHideProtected())) {
            // Keep restricted qualifiers for access checks after class specialization.
            if (m_statep->forPrimary()) {
                m_ds.m_unresolvedClass = true;
                return;
            }
            const VSymEnt* const symp = m_statep->getNodeSym(tdefp);
            V3Class::checkMemberAccess(nodep, tdefp, VN_CAST(symp->classOrPackagep(), Class),
                                       VN_CAST(m_modp, Class));
        }
        {
            VL_RESTORER_COPY(m_ds);
            VL_RESTORER(m_pinSymp);

            // ClassRef's have pins, so track
            if (nodep->classOrPackageSkipp()) {
                m_pinSymp = m_statep->getNodeSym(nodep->classOrPackageSkipp());
            } else if (nodep->name() != "local::") {
                return;
            }

            AstClass* const refClassp = VN_CAST(nodep->classOrPackageSkipp(), Class);
            // Make sure any extends() are properly imported within referenced class
            if (refClassp && !m_statep->forPrimary()) classExtendImport(refClassp);

            if (m_statep->forPrimary() && refClassp && !nodep->paramsp()
                && nodep->classOrPackageSkipp()->hasGParam()
                // Don't warn on typedefs, which are hard to know if there's a param somewhere
                // buried
                && VN_IS(nodep->classOrPackageNodep(), Class)
                // References to class:: within class itself, including from its nested
                // classes, are OK per IEEE (UVM does this)
                && !insideClass(refClassp)) {
                nodep->v3warn(
                    NONSTD,
                    "Reference to parameterized class without #() (IEEE 1800-2023 8.25.1)\n"
                        << nodep->warnMore() << "... Suggest use '"
                        << nodep->classOrPackageNodep()->prettyName() << "#()'");
                // As other simulators do, use the default specialization. Add the same
                // placeholder pin V3LinkCells makes for '#()' so it is linked below.
                AstPin* const pinp = new AstPin{nodep->fileline(), 1, "__paramNumber1", nullptr};
                pinp->param(true);
                nodep->addParamsp(pinp);
            }

            if (m_statep->forPrimary() && m_ds.m_dotPos != DP_PACKAGE) {
                // Usually resolved by the parser, so look up for the check. Only an entry of
                // the class or package referenced, as e.g. a variable of the same name is in
                // another name space (IEEE 1800-2023 3.13).
                const VSymEnt* const foundp = m_ds.m_dotSymp->findIdFallback(nodep->name());
                if (foundp && foundp->nodep() == nodep->classOrPackageNodep()) {
                    checkWildcardImportRef(nodep, foundp);
                }
            }
            m_ds.init(m_curSymp);
            UINFO(4, indent() << "(Backto) Link ClassOrPackageRef: " << nodep);
            iterateChildren(nodep);
        }

        if (nodep->name() == "local::") {
            if (!m_randSymp && !m_randMethodCallp) {
                nodep->v3error("Illegal 'local::' outside 'randomize() with'"
                               " (IEEE 1800-2023 18.7.1)");
                m_ds.m_dotErr = true;
                return;
            }
        }
        if (m_ds.m_dotPos == DP_PACKAGE && nodep->classOrPackageSkipp()) {
            m_ds.m_dotSymp = m_statep->getNodeSym(nodep->classOrPackageSkipp());
            UINFO(9, indent() << "set sym " << m_ds.ascii());
        }
    }
    void visit(AstConstraint* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        checkNoDot(nodep);
        if (nodep->isExternDef()) {
            if (const VSymEnt* const foundp
                = m_curSymp->findIdFallback("extern " + nodep->name())) {
                const AstConstraint* const protop = VN_AS(foundp->nodep(), Constraint);
                // Copy specifiers.
                // External definition cannot have any specifiers, so no value will be overwritten.
                nodep->isStatic(protop->isStatic());
            } else {
                nodep->v3error("extern not found that declares " + nodep->prettyNameQ());
            }
        }
        if (nodep->isExternProto()) {
            if (!m_curSymp->findIdFallback(nodep->name()) && nodep->isExternExplicit()) {
                nodep->v3warn(PROTOTYPEMIS, "Definition not found for extern prototype "
                                                << nodep->prettyNameQ());
            }
        }
        VL_RESTORER(m_curSymp);
        VL_RESTORER_COPY(m_ds);
        m_ds.m_dotSymp = m_curSymp = m_statep->getNodeSym(nodep);
        iterateChildren(nodep);
    }
    void visit(AstConstraintRef* nodep) override {
        if (nodep->user3SetOnce()) return;
        LINKDOT_VISIT_START();
        UINFO(8, indent() << "visit " << nodep);
        UINFO(8, indent() << m_ds.ascii());
        // No children defined
    }
    // Inspect only writes under the force/release LHS, not RHS reads or select indices.
    void resolveForceLhs(AstNodeExpr* lhsp) {
        VL_RESTORER(m_inForceLhs);
        m_inForceLhs = m_statep->forScopeCreation();
        iterateAndNextNull(lhsp);
    }
    void visit(AstAssignForce* nodep) override {
        LINKDOT_VISIT_START();
        checkNoDot(nodep);
        iterateAndNextNull(nodep->rhsp());
        resolveForceLhs(nodep->lhsp());
    }
    void visit(AstRelease* nodep) override {
        LINKDOT_VISIT_START();
        checkNoDot(nodep);
        resolveForceLhs(nodep->lhsp());
    }
    void visit(AstVarRef* nodep) override {
        // VarRef: Resolve its reference
        // ParseRefs are used the first pass (forPrimary) so we shouldn't get can't find
        // errors here now that we have a VarRef.
        // No checkNoDot; created and iterated from a parseRef
        LINKDOT_VISIT_START();
        iterateChildren(nodep);
        if (!nodep->varp()) {
            UINFO(9, indent() << "linkVarRef se" << cvtToHex(m_curSymp) << "  n=" << nodep);
            UASSERT_OBJ(m_curSymp, nodep, "nullptr lookup symbol table");
            VSymEnt* const foundp = m_curSymp->findIdFallback(nodep->name());
            if (AstVar* const varp = foundp ? foundToVarp(foundp, nodep) : nullptr) {
                nodep->varp(varp);
                updateVarUse(nodep->varp());
                // Generally set by parse, but might be an import
                nodep->classOrPackagep(foundp->classOrPackagep());
            }
            if (VL_UNCOVERABLE(!nodep->varp())) {
                nodep->v3error("Can't find definition of signal, again: "  // LCOV_EXCL_LINE
                               << nodep->prettyNameQ());
            }
        }
        AstVarScope* vscp = nodep->varScopep();
        if (vscp && m_inForceLhs && nodep->access().isWriteOrRW()) {
            m_statep->checkForceConnection(vscp, nodep);
        }
        if (vscp && vscp->user2p() != vscp && m_replaceWithAlias) {
            vscp = LinkDotScopeVisitor::getAlias(vscp);
            nodep->varp(vscp->varp());
            nodep->varScopep(vscp);
            updateVarUse(nodep->varp());
            UINFO(7, indent() << "Resolved " << nodep);  // Also prints taskp
        }
    }
    void visit(AstAssertCtlTarget* nodep) override {
        VL_RESTORER(m_assertCtlModuleRelative);
        m_assertCtlModuleRelative = nodep->moduleRelative();
        iterateChildren(nodep);
    }
    static const AstNodeDType* resolvedVarDTypep(AstVar* varp) {
        // A variable's type with its parameters resolved, as V3Param does for type parameters
        if (AstNodeDType* const childp = varp->childDTypep()) V3Width::widthParamsEdit(childp);
        return varp->subDTypep();
    }
    static void resolvedDTypeKey(std::ostream& os, const AstNodeDType* dtypep) {
        // Every compile-time fact of a resolved type. A kind not modelled here keys by its node,
        // so differs from any other node
        dtypep = dtypep->skipRefToEnump();
        os << dtypep->typeName() << '/' << dtypep->width() << (dtypep->isSigned() ? 's' : 'u');
        const AstNodeDType* subp = dtypep->subDTypep();
        if (const AstBasicDType* const basicp = VN_CAST(dtypep, BasicDType)) {
            if (basicp->rangep()) {  // Not yet resolved
                os << '/' << cvtToHex(dtypep);
                return;
            }
            os << '/' << basicp->prettyName() << '[' << basicp->declRange().left() << ':'
               << basicp->declRange().right() << ']';
            subp = nullptr;
        } else if (const AstNodeArrayDType* const arrayp = VN_CAST(dtypep, NodeArrayDType)) {
            if (!VN_IS(arrayp->rangep()->leftp(), Const)
                || !VN_IS(arrayp->rangep()->rightp(), Const)) {
                os << '/' << cvtToHex(dtypep);
                return;
            }
            os << '[' << arrayp->left() << ':' << arrayp->right() << ']';
        } else if (const AstQueueDType* const queuep = VN_CAST(dtypep, QueueDType)) {
            if (queuep->boundp() && !VN_IS(queuep->boundp(), Const)) {
                os << '/' << cvtToHex(dtypep);
                return;
            }
            os << "[$";
            if (queuep->boundp()) os << ':' << queuep->boundConst();
            os << ']';
        } else if (const AstAssocArrayDType* const assocp = VN_CAST(dtypep, AssocArrayDType)) {
            os << '[';
            resolvedDTypeKey(os, assocp->keyDTypep());
            os << ']';
        } else if (VN_IS(dtypep, DynArrayDType) || VN_IS(dtypep, WildcardArrayDType)
                   || VN_IS(dtypep, ConstDType)) {
        } else if (const AstEnumDType* const enump = VN_CAST(dtypep, EnumDType)) {
            for (const AstEnumItem* itemp = enump->itemsp(); itemp;
                 itemp = VN_AS(itemp->nextp(), EnumItem)) {
                const AstConst* const constp = VN_CAST(itemp->valuep(), Const);
                os << '{' << itemp->name() << '=';
                if (constp) {
                    os << constp->num().ascii();
                } else {
                    os << cvtToHex(itemp);
                }
                os << '}';
            }
        } else if (const AstNodeUOrStructDType* const structp
                   = VN_CAST(dtypep, NodeUOrStructDType)) {
            os << (structp->packed() ? 'p' : 'u');
            for (const AstMemberDType* memberp = structp->membersp(); memberp;
                 memberp = VN_AS(memberp->nextp(), MemberDType)) {
                os << '{' << memberp->name() << '@' << memberp->lsb() << ':';
                resolvedDTypeKey(os, memberp->subDTypep());
                os << '}';
            }
            subp = nullptr;
        } else if (const AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType)) {
            os << '/' << cvtToHex(classRefp->classp());
        } else if (const AstIfaceRefDType* const ifaceRefp = VN_CAST(dtypep, IfaceRefDType)) {
            os << '/' << cvtToHex(ifaceRefp->ifacep()) << '/' << cvtToHex(ifaceRefp->modportp());
        } else {
            os << '/' << cvtToHex(dtypep);
            return;
        }
        if (subp) {
            os << '(';
            resolvedDTypeKey(os, subp);
            os << ')';
        }
    }
    static bool sameResolvedDType(const AstNodeDType* ap, const AstNodeDType* bp) {
        if (!ap || !bp) return ap == bp;
        if (ap == bp) return true;
        std::ostringstream akey;
        std::ostringstream bkey;
        resolvedDTypeKey(akey, ap);
        resolvedDTypeKey(bkey, bp);
        return akey.str() == bkey.str();
    }
    static bool sameVirtIfaceTarget(AstNode* ap, AstNode* bp) {
        // Whether reaching bp instead of ap gives the same compile-time facts
        if (ap == bp) return true;
        AstVar* const avarp = VN_CAST(ap, Var);
        AstVar* const bvarp = VN_CAST(bp, Var);
        if (!avarp || !bvarp || avarp->isParam() != bvarp->isParam()) return false;
        if (!sameResolvedDType(resolvedVarDTypep(avarp), resolvedVarDTypep(bvarp))) return false;
        return !avarp->isParam()
               || (avarp->valuep() && bvarp->valuep()
                   && avarp->valuep()->sameTree(bvarp->valuep()));
    }
    static string virtIfaceInstPath(const VSymEnt* symp) {
        // Hierarchical name of an instance's symbol, e.g. 't.h1.g.p'
        string path;
        for (; symp && symp->parentp(); symp = symp->parentp()) {
            if (VN_IS(symp->nodep(), NodeModule) && symp->parentp()->parentp()) continue;
            const string name = AstNode::prettyName(symp->nodep()->name());
            path = path.empty() ? name : name + "." + path;
        }
        return path;
    }
    void checkVirtIfaceRef(AstNode* refp, VSymEnt* dotSymp, const string& dotted,
                           AstNode* targetp) {
        // An interface used as a virtual interface has a single module (see V3Param), so a
        // reference outside it is resolved for each instance after its one compilation
        if (!m_statep->forParamed() || !m_statep->isVirtIface(m_modp) || dotted.empty()) return;
        for (const VSymEnt* symp = dotSymp; symp; symp = symp->parentp()) {
            if (symp == m_modSymp) return;  // Inside the interface
        }
        const string refName = AstNode::prettyNameQ(dotted + "." + refp->name());
        if (m_statep->virtIfaceWarnOnce(VN_AS(m_modp, Iface))) {
            refp->v3warn(NONSTD, "Non-standard hierarchical reference "
                                     << refName << " outside interface " << m_modp->prettyNameQ()
                                     << ", which is used as a virtual interface"
                                        " (IEEE 1800-2023 25.9).");
        }
        for (VSymEnt* const instSymp : m_statep->modInstSyms(m_modp)) {
            if (instSymp == m_modSymp) continue;
            string baddot;
            VSymEnt* okSymp = nullptr;
            VSymEnt* const instDotSymp
                = m_statep->findDotted(refp->fileline(), instSymp, dotted, baddot, okSymp, true);
            VSymEnt* const foundp
                = instDotSymp
                      ? m_statep->findSymPrefixed(instDotSymp, refp->name(), baddot, true, true)
                      : nullptr;
            AstNode* const otherp = foundp ? foundp->nodep() : nullptr;
            if (sameVirtIfaceTarget(targetp, otherp)) continue;
            refp->v3error("Hierarchical reference "
                          << refName << " outside interface " << m_modp->prettyNameQ()
                          << ", which is used as a virtual interface, refers to different"
                             " declarations in its instances (IEEE 1800-2023 25.9).\n"
                          << refp->warnContextPrimary() << '\n'
                          << refp->warnMore() << "... In instance "
                          << AstNode::prettyNameQ(virtIfaceInstPath(m_modSymp)) << '\n'
                          << targetp->warnOther() << "... Declaration\n"
                          << targetp->warnContextSecondary() << '\n'
                          << refp->warnMore() << "... In instance "
                          << AstNode::prettyNameQ(virtIfaceInstPath(instSymp)) << '\n'
                          << (otherp ? otherp->warnOther() + "... Declaration\n"
                                           + otherp->warnContextSecondary()
                                     : refp->warnMore() + "... Not found"));
            return;
        }
    }
    void visit(AstVarXRef* nodep) override {
        // VarRef: Resolve its reference
        // We always link even if varp() is set, because the module we choose may change
        // due to creating new modules, flattening, etc.
        if (nodep->user3SetOnce()) return;
        LINKDOT_VISIT_START();
        UINFO(8, indent() << "visit " << nodep);
        // No checkNoDot; created and iterated from a parseRef
        if (!m_modSymp) {
            // Module that is not in hierarchy.  We'll be dead code eliminating it later.
            UINFO(9, "Dead module for " << nodep);
            nodep->varp(nullptr);
        } else {
            VSymEnt* lookupSymp = m_assertCtlModuleRelative ? m_modSymp : m_curSymp;
            if (!m_assertCtlModuleRelative && !nodep->inlinedDots().empty()) {
                lookupSymp = findInlinedDotsSym(nodep, nodep->inlinedDots());
            }
            const bool firstId = !m_assertCtlModuleRelative;
            if (nodep->assertCtlOptional()) {
                string baddot;
                VSymEnt* okSymp = nullptr;
                VSymEnt* const optionalp = m_statep->findDotted(
                    nodep->fileline(), lookupSymp, nodep->dotted(), baddot, okSymp, firstId);
                // Scoping materializes only the routes selected for this concrete caller.
                UASSERT_OBJ(optionalp || !m_statep->forScopeCreation(), nodep,
                            "Assertion control route missing from its caller");
                if (!optionalp) return;
            }
            string baddot;
            VSymEnt* okSymp;
            bool modport;
            bool upward;
            bool connModport;
            VSymEnt* const dotSymp
                = findDottedRefSymp(nodep, lookupSymp, nodep->dotted(), baddot, okSymp, &modport,
                                    firstId, &upward, &connModport);
            if (!dotSymp) return;

            if (!m_statep->forScopeCreation()) {
                VSymEnt* foundp = nullptr;
                if (modport) {
                    // This is a copy of findSymPrefixed with few modifications.
                    // This searches without a fallback like findSymPrefixed but if lookup fails it
                    // will check one fallback (fallback of modport shall be interface) and take
                    // only L and G PARAMs since they should be visible from a modport always.
                    string prefix = dotSymp->symPrefix();
                    while (!foundp) {
                        foundp = dotSymp->findIdFlat(prefix + nodep->name());
                        if (foundp) break;
                        UASSERT_OBJ(dotSymp->fallbackp(), nodep, "Modports shall have fallback");
                        foundp = dotSymp->fallbackp()->findIdFlat(prefix + nodep->name());
                        if (const AstVar* const varp = foundToVarp(foundp, nodep)) {
                            if (!varp->isParam()) foundp = nullptr;
                        }
                        if (prefix.empty()) break;
                        string nextPrefix = LinkDotState::removeLastInlineScope(prefix);
                        if (prefix == nextPrefix) break;
                        prefix = std::move(nextPrefix);
                    }
                    if (!foundp && connModport) foundp = connModportUnlisted(nodep, dotSymp);
                    baddot = nodep->name();
                } else if (isGlobalClockXRef(nodep)) {
                    foundp = findGlobalClockEventSymp(dotSymp, baddot);
                } else {
                    foundp = m_statep->findSymPrefixed(dotSymp, nodep->name(), baddot, true, true);
                }
                if (m_inSens && foundp) {
                    if (AstClocking* const clockingp = sensClockingp(foundp->nodep())) {
                        foundp = getCreateClockingEventSymEnt(clockingp);
                    }
                }
                AstVar* const varp = foundp ? foundToVarp(foundp, nodep, connModport) : nullptr;
                if (!varp && nodep->assertCtlOptional()) return;  // Another elaboration's site
                nodep->varp(varp);
                // A re-resolved read net endpoint can become writable during Width's
                // port coercion. Keep its input-only view, without extending handle or
                // variable permissions to their pointee accesses.
                if (m_statep->forParamed() && varp && varp->isNetOrNetPort()
                    && nodep->access().isReadOnly()) {
                    if (const AstModportVarRef* const mvarp
                        = VN_CAST(foundp->nodep(), ModportVarRef)) {
                        if (mvarp->direction().isReadOnly()) {
                            nodep->readOnlyModport(true);
                            nodep->connModport(connModport);
                        }
                    }
                }
                nodep->upward(upward);
                updateVarUse(nodep->varp());
                UINFO(7, indent() << "Resolved " << nodep);  // Also prints varp
                // If found, check if it's ok to access in case it's in a hier_block
                if (nodep->varp() && errorHierNonPort(nodep, nodep->varp(), dotSymp)) return;
                if (!nodep->varp() && isGlobalClockXRef(nodep)) {
                    nodep->v3error(globalClockMissingMessage);
                    return;
                }
                // Only static variables can be referenced hierarchically (IEEE 1800-2023 6.21),
                // but a path from within an automatic variable's scope through the scopes
                // enclosing the reference refers to the variable of the current activation, so
                // is accepted, as upstream always has (t_var_init_static_automatic)
                if (nodep->varp() && nodep->varp()->lifetime().isAutomatic()
                    && !nodep->varp()->isClassMember()
                    && !isEnclosingPath(dotSymp, m_curSymp, nodep->dotted())) {
                    nodep->v3error("Hierarchical reference to automatic variable "
                                   << nodep->varp()->prettyNameQ()
                                   << " from outside its scope (IEEE 1800-2023 6.21).");
                }
                if (!nodep->varp()) {
                    if (resolveAfterParam() || unelaborated()) return;  // Not reported here
                    nodep->v3error("Can't find definition of "
                                   << AstNode::prettyNameQ(baddot) << " in dotted signal: '"
                                   << nodep->dotted() + "." + nodep->prettyName() << "'\n"
                                   << nodep->warnContextPrimary()
                                   << okSymp->cellErrorScopes(nodep));
                    return;
                }
                // Only a loop generate block instance has a localparam for its genvar
                if (varp->isGenVar()) {
                    nodep->v3error("Genvar " << nodep->prettyNameQ()
                                             << " used outside generate for loop"
                                                " (IEEE 1800-2023 27.4)");
                }
                checkVirtIfaceRef(nodep, dotSymp, nodep->dotted(), nodep->varp());
            } else {
                // A modport expression port name hides an interface item of the same name
                AstVarScope* vscp = findVirtualPortVarScope(dotSymp, nodep->name());
                if (!vscp) {
                    VSymEnt* const foundp = isGlobalClockXRef(nodep)
                                                ? findGlobalClockEventSymp(dotSymp, baddot)
                                                : m_statep->findSymPrefixed(dotSymp, nodep->name(),
                                                                            baddot, true, true);
                    vscp = foundp ? VN_CAST(foundp->nodep(), VarScope) : nullptr;
                }
                // If found, check if it's ok to access in case it's in a hier_block
                if (vscp && errorHierNonPort(nodep, vscp->varp(), dotSymp)) return;
                if (nodep->assertCtlOptional()) {
                    UASSERT_OBJ(vscp, nodep, "Assertion control site missing from its caller");
                    UASSERT_OBJ(vscp->varp() == nodep->varp(), nodep,
                                "Assertion control site bound to another elaboration");
                    nodep->assertCtlOptional(false);
                }
                if (!vscp && isGlobalClockXRef(nodep)) {
                    nodep->v3error(globalClockMissingMessage);
                } else if (!vscp) {
                    nodep->v3error("Can't find varpin scope of "
                                   << AstNode::prettyNameQ(baddot) << " in dotted signal: '"
                                   << nodep->dotted() + "." + nodep->prettyName() << "'\n"
                                   << nodep->warnContextPrimary()
                                   << okSymp->cellErrorScopes(nodep));
                } else {
                    if (m_inForceLhs && nodep->access().isWriteOrRW()) {
                        m_statep->checkForceConnection(vscp, nodep);
                    }
                    if (vscp->user2p() && m_replaceWithAlias) {
                        vscp = LinkDotScopeVisitor::getAlias(vscp);
                    }
                    if (nodep->upward() && vscp->varp()->isParam()) {
                        // An upwards reference (IEEE 1800-2023 23.8) resolves to the parameter
                        // of this instance, but was typed with that of one instance, so the
                        // parameters of all instances of the referencing module must match
                        const string key
                            = upwardRefKey(nodep->inlinedDots(), nodep->dotted(), nodep->name());
                        const AstVar*& firstVarpr
                            = m_upwardParams.emplace(key, vscp->varp()).first->second;
                        if (firstVarpr
                            && !upwardParamCompatible(nodep, firstVarpr, vscp->varp())) {
                            nodep->v3warn(E_UNSUPPORTED,
                                          "Unsupported: Upwards reference to parameter "
                                              << nodep->prettyNameQ()
                                              << " with a different data type in each instance\n"
                                              << nodep->warnMore()
                                              << "... Suggest declaring the parameter with an"
                                                 " explicit data type");
                            firstVarpr = nullptr;  // Report once
                        }
                        // Parameters are constants, replace as V3Const and V3Begin would have
                        AstNodeExpr* const valuep = VN_AS(vscp->varp()->valuep(), NodeExpr);
                        const AstConst* const constp = VN_CAST(valuep, Const);
                        AstNodeExpr* const newp
                            = !constp ? V3ConstPool::find(valuep)
                              : constp->num().isOpaque()
                                  ? valuep->cloneTree(false)
                                  // At the width the reference was typed with, see above
                                  : new AstConst{nodep->fileline(),
                                                 constAtWidth(constp, nodep->width(),
                                                              VN_IS(nodep->backp(), ExtendS))};
                        newp->fileline(nodep->fileline());
                        nodep->replaceWithKeepDType(newp);
                        VL_DO_DANGLING(pushDeletep(nodep), nodep);
                        UINFO(9, indent() << "new " << newp);
                        return;
                    }
                    // Convert the VarXRef to a VarRef, so we don't need
                    // later optimizations to deal with VarXRef.
                    nodep->varp(vscp->varp());
                    nodep->varScopep(vscp);
                    updateVarUse(nodep->varp());
                    UINFO(7, indent() << "Resolved " << nodep);  // Also prints taskp
                    AstVarRef* const newvscp
                        = new AstVarRef{nodep->fileline(), vscp, nodep->access()};
                    newvscp->foreignRead(nodep->foreignRead());
                    nodep->replaceWith(newvscp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    UINFO(9, indent() << "new " << newvscp);  // Also prints taskp
                }
            }
        }
    }
    void visit(AstEnumDType* nodep) override {
        LINKDOT_VISIT_START();
        iterateChildren(nodep);
        AstRefDType* const refdtypep = VN_CAST(nodep->subDTypep(), RefDType);
        if (refdtypep && (nodep == refdtypep->subDTypep())) {
            refdtypep->v3error("Self-referential enumerated type definition");
        }
    }
    void visit(AstNodeUOrStructDType* nodep) override {
        LINKDOT_VISIT_START();
        symIterateChildren(nodep, m_statep->getNodeSym(nodep));
    }
    void visit(AstEnumItemRef* nodep) override {
        // Resolve its reference
        // EnumItemRefs are created by the first pass, but V3Param may regenerate due to
        // a parameterized class/module, so we shouldn't get can't find errors.
        // No checkNoDot; created and iterated from a parseRef
        if (nodep->user3SetOnce()) return;
        LINKDOT_VISIT_START();
        if (m_statep->forParamed() && !nodep->dotted().empty() && m_modSymp) {
            // Hierarchical reference, relink as V3Param may have specialized the module
            string baddot;
            VSymEnt* okSymp = nullptr;
            VSymEnt* const dotSymp
                = findDottedRefSymp(nodep, m_curSymp, nodep->dotted(), baddot, okSymp);
            if (!dotSymp) return;
            VSymEnt* const foundp
                = m_statep->findSymPrefixed(dotSymp, nodep->name(), baddot, true, true);
            AstEnumItem* const itemp = foundp ? VN_CAST(foundp->nodep(), EnumItem) : nullptr;
            if (!itemp) {
                nodep->v3error("Enum item " << nodep->prettyNameQ() << " not found in "
                                            << AstNode::prettyNameQ(nodep->dotted()) << '\n'
                                            << nodep->warnContextPrimary());
                return;
            }
            nodep->itemp(itemp);
            UINFO(9, indent() << " relinked " << nodep);
        }
        if (!nodep->itemp()) {
            UINFO(9, indent() << "linkEnumRef se" << cvtToHex(m_curSymp) << "  n=" << nodep);
            UASSERT_OBJ(m_curSymp, nodep, "nullptr lookup symbol table");
            VSymEnt* const foundp = m_curSymp->findIdFallback(nodep->name());
            if (AstEnumItem* const itemp = foundp ? VN_CAST(foundp->nodep(), EnumItem) : nullptr) {
                nodep->itemp(itemp);
                nodep->classOrPackagep(foundp->classOrPackagep());
                UINFO(9, indent() << " resolved " << nodep);
            }
            if (VL_UNCOVERABLE(!nodep->itemp())) {
                nodep->v3error("Can't find definition of enum item, again: "  // LCOV_EXCL_LINE
                               << nodep->prettyNameQ());
            }
        }
        iterateChildren(nodep);
    }
    void visit(AstMethodCall* nodep) override {
        // Created here so should already be resolved.
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        VL_RESTORER_COPY(m_ds);
        VL_RESTORER(m_randSymp);
        VL_RESTORER(m_randMethodCallp);
        {
            m_ds.init(m_curSymp);
            if (nodep->name() == "randomize" && (nodep->argsp() || nodep->withp())) {
                const AstNodeDType* fromDtp = nodep->fromp()->dtypep();
                if (!fromDtp) {
                    if (const AstNodeVarRef* const varRefp = VN_CAST(nodep->fromp(), NodeVarRef)) {
                        fromDtp = varRefp->varp()->subDTypep();
                    } else {
                        fromDtp = getExprDTypep(nodep->fromp());
                    }
                    if (!fromDtp && !m_ds.m_unresolvedClass) {
                        if (nodep->withp()) {
                            nodep->v3warn(
                                E_UNSUPPORTED,
                                "Unsupported: 'randomize() with' on complex expressions");
                        } else {
                            nodep->v3warn(E_UNSUPPORTED,
                                          "Unsupported: Inline random variable control with "
                                          "'randomize()' called on complex expressions");
                        }
                    }
                }
                if (fromDtp) {
                    const AstNodeDType* const resolvedDtp = fromDtp->skipRefOrNullp();
                    // Type references may remain unresolved in the primary pass
                    if (m_statep->forPrimary()
                        && (isParamedClassRefDType(fromDtp) || !resolvedDtp)) {
                        m_ds.m_unresolvedClass = true;
                    } else {
                        const AstClassRefDType* const classDtp
                            = VN_CAST(resolvedDtp, ClassRefDType);
                        if (!classDtp) {
                            nodep->v3error("'randomize() with' on a non-class-instance "
                                           << fromDtp->prettyNameQ());
                        } else {
                            // Import inherited members in case the class was not visited yet.
                            // This also records whether it has a parameterized base class.
                            classExtendImport(classDtp->classp());
                            if (m_statep->forPrimary()
                                && m_extendsParam.count(classDtp->classp())) {
                                // Inherited members are unavailable until the base class is
                                // specialized. Defer lookup rather than incorrectly binding
                                // names in the caller.
                                m_ds.m_unresolvedClass = true;
                            } else {
                                m_randSymp = m_statep->getNodeSym(classDtp->classp());
                            }
                        }
                    }
                }
                // Not earlier, as the class linked above may hold a 'local::' or 'super.' itself
                m_randMethodCallp = nodep;
            }
            iterateChildren(nodep);
        }
    }
    void visit(AstVar* nodep) override {
        LINKDOT_VISIT_START();
        checkNoDot(nodep);
        VL_RESTORER(m_isParam);
        VL_RESTORER(m_inClassHeader);
        m_isParam = nodep->varType().isParam();
        if (m_isParam) m_inClassHeader = inClassPorts(nodep);
        VL_RESTORER(m_declFlp);
        VL_RESTORER(m_declSymp);
        declarationAt(nodep->fileline());
        iterateAndNextNull(nodep->childDTypep());
        iterateAndNextNull(nodep->delayp());
        {
            VL_RESTORER(m_argDefaultSymp);
            if (m_ftaskp && nodep->isIO()) m_argDefaultSymp = m_curSymp->fallbackp();
            iterateAndNextNull(nodep->valuep());
        }
        iterateAndNextNull(nodep->attrsp());
        if (m_statep->forPrimary() && nodep->isIO() && !m_ftaskp && !nodep->user4()) {
            nodep->v3error(
                "Input/output/inout does not appear in port list: " << nodep->prettyNameQ());
        }
    }
    void visit(AstInitialAutomaticStmt* nodep) override { iterateInitializers(nodep->stmtsp()); }
    void visit(AstInitialStaticStmt* nodep) override { iterateInitializers(nodep->stmtsp()); }
    // Iterate variable initializations, with each value part of the variable's declaration
    void iterateInitializers(AstNode* stmtsp) {
        for (AstNode* stmtp = stmtsp; stmtp; stmtp = stmtp->nextp()) {
            AstNodeAssign* const assignp = VN_AS(stmtp, NodeAssign);
            iterate(assignp->lhsp());
            VL_RESTORER(m_declFlp);
            VL_RESTORER(m_declSymp);
            declarationAt(assignp->rhsp()->fileline());
            iterate(assignp->rhsp());
        }
    }
    void visit(AstVarScope* nodep) override {
        LINKDOT_VISIT_START();
        checkNoDot(nodep);
        iterateChildren(nodep);
        AstVarScope* aliasp = LinkDotScopeVisitor::getAlias(nodep);
        if (aliasp && aliasp != nodep && !nodep->varp()->isIfaceRef()) {
            // Aliased variable might still be references from outside,
            // eg through the VPI, and is traced, so we need the value to propagate.
            // TODO: this means external writes to the LHS (e.g.: through the VPI) don't work
            AstAssignW* const assignp = new AstAssignW{
                nodep->fileline(), new AstVarRef{nodep->fileline(), nodep, VAccess::WRITE},
                new AstVarRef{nodep->fileline(), aliasp, VAccess::READ}};
            assignp->user2(true);
            nodep->scopep()->addBlocksp(new AstAlways{assignp});
            // Propagate attributes and lint state of the replaced variable,
            // because all references to it are replaced with references to the alias variable
            aliasp->varp()->propagateAttrFrom(nodep->varp());
            aliasp->varp()->fileline()->modifyStateInherit(nodep->varp()->fileline());
        }
    }
    void visit(AstNodeFTaskRef* nodep) override {
        if (nodep->user3SetOnce()) return;
        LINKDOT_VISIT_START();
        UINFO(8, indent() << "visit " << nodep);
        UINFO(8, indent() << m_ds.ascii());
        if (m_ds.m_dotPos != DP_MEMBER || nodep->name() != "randomize") {
            // Visit arguments at the beginning.
            // They may be visitted even if the current node can't be linked now.
            const bool thisRandWith = nodep->name() == "randomize" && nodep->withp()
                                      && VN_IS(m_modp, Class)
                                      && !VN_IS(nodep->classOrPackagep(), Package)  // std::
                                      && (!m_ds.m_dotp || isDotThisReference(m_ds.m_dotp)
                                          || isDotSuperReference(m_ds.m_dotp));
            VL_RESTORER_COPY(m_ds);
            VL_RESTORER(m_randSymp);
            m_ds.init(m_curSymp);
            // Only the with section should be visited with m_randSymp set
            iterateAndNextNull(nodep->argsp());
            iterateNull(nodep->scopeNamep());
            if (thisRandWith) {
                // Inherited members of a parameterized base are only visible post-V3Param
                if (m_statep->forPrimary() && m_insideClassExtParam) {
                    m_ds.m_unresolvedClass = true;
                } else {
                    m_randSymp = m_statep->getNodeSym(m_modp);
                }
            }
            iterateNull(nodep->withp());
        }

        if (m_ds.m_super) {
            if (AstFuncRef* const funcRefp = VN_CAST(nodep, FuncRef)) {
                funcRefp->superReference(true);
            } else if (AstTaskRef* const taskRefp = VN_CAST(nodep, TaskRef)) {
                taskRefp->superReference(true);
            }
        }

        VL_RESTORER(m_randSymp);

        bool first = !m_ds.m_dotp || m_ds.m_dotPos == DP_FIRST;
        bool staticAccess = false;
        if (m_ds.m_unresolvedClass) {
            // Unable to link before V3Param
            return;
        } else if (m_ds.m_unresolvedCell && m_ds.m_dotPos == DP_FINAL && m_ds.m_unlinkedScopep) {
            AstNodeFTaskRef* const newftaskp = nodep->cloneTree(false);
            newftaskp->dotted(m_ds.m_dotText);
            AstNode* const newp = new AstUnlinkedRef{nodep->fileline(), newftaskp, nodep->name(),
                                                     m_ds.m_unlinkedScopep->unlinkFrBack()};
            m_ds.m_unlinkedScopep = nullptr;
            m_ds.m_unresolvedCell = false;
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        } else if (m_ds.m_dotp && m_ds.m_dotPos == DP_PACKAGE) {
            UASSERT_OBJ(VN_IS(m_ds.m_dotp->lhsp(), ClassOrPackageRef), m_ds.m_dotp->lhsp(),
                        "Bad package link");
            staticAccess = true;
            AstClassOrPackageRef* const cpackagerefp
                = VN_AS(m_ds.m_dotp->lhsp(), ClassOrPackageRef);
            if (cpackagerefp->name() == "local::") {
                m_randSymp = nullptr;
                first = true;
            } else if (!cpackagerefp->classOrPackageSkipp()) {
                VSymEnt* const foundp = m_statep->resolveClassOrPackage(
                    m_ds.m_dotSymp, cpackagerefp, true, false, ":: reference");
                if (foundp) nodep->classOrPackagep(cpackagerefp->classOrPackageSkipp());
            } else {
                nodep->classOrPackagep(cpackagerefp->classOrPackageSkipp());
            }
            // 'Class::method()' names that class's implementation, so like 'super.' it is
            // not dispatched virtually (IEEE 1800-2023 8.23)
            if (VN_IS(nodep->classOrPackagep(), Class)) nodep->superReference(true);
            // Keep the cell path, so V3Param can relink the call to the cell's specialization
            if (!m_ds.m_dotText.empty() && VN_IS(nodep->classOrPackagep(), Class)) {
                std::string path;
                for (const AstNode* np = nodep->classOrPackagep(); VN_IS(np, Class);
                     np = np->aboveLoopp()) {
                    path = path.empty() ? np->name() : np->name() + "." + path;
                }
                nodep->dotted(m_ds.m_dotText + "." + path);
            }
            // Class/package :: HERE function() . method_called_on_function_return_value()
            m_ds.m_dotPos = DP_MEMBER;
        } else if (m_ds.m_dotp && m_ds.m_dotPos == DP_FINAL) {
            nodep->dotted(m_ds.m_dotText);  // Maybe ""
            if (m_ds.m_unresolvedDeferred) return;  // Link after V3Param
            // Only flag FTaskRefs through generate-if/case blocks that may be
            // pruned.  GenFor and plain begin-blocks won't be pruned by V3Param.
            // VarXRef uses the broader m_genBlk flag (set for all GenBlocks)
            // because genfor unrolling also removes variables.
            if (m_ds.m_genIfBlk) nodep->containsGenBlock(true);
        } else if (m_ds.m_dotp && m_ds.m_dotPos == DP_MEMBER) {
            // Found a Var, everything following is method call.
            // {scope}.{var}.HERE {method} ( ARGS )
            AstNodeExpr* const varEtcp = VN_AS(m_ds.m_dotp->lhsp()->unlinkFrBack(), NodeExpr);
            AstArg* const argsp = nodep->argsp();
            if (argsp) argsp->unlinkFrBackWithNext();
            AstMethodCall* const newp = new AstMethodCall{nodep->fileline(), varEtcp,
                                                          VFlagChildDType{}, nodep->name(), argsp};
            if (AstWith* const withp = nodep->withp()) newp->withp(withp->unlinkFrBack());
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        } else if (m_ds.m_dotp && (m_ds.m_dotPos == DP_SCOPE || m_ds.m_dotPos == DP_FIRST)) {
            // {scope}.HERE function() . method_called_on_function_return_value()
            nodep->dotted(m_ds.m_dotText);  // Maybe ""
            m_ds.m_dotPos = DP_MEMBER;
            m_ds.m_dotText = "";
        } else if (!m_ds.m_disablep) {
            // visit(AstDisable*) setup the dot handling
            checkNoDot(nodep);
        }
        if (nodep->classOrPackagep() && nodep->taskp()) {
            // References into packages don't care about cell hierarchy.
        } else if (!m_modSymp) {
            // Module that is not in hierarchy.  We'll be dead code eliminating it later.
            UINFO(9, indent() << "Dead module for " << nodep);
            nodep->taskp(nullptr);
        } else if (nodep->dotted() == "" && nodep->taskp()) {
            // Earlier should have setup the links
            // Might be under a BEGIN we're not processing, so don't relink it
        } else {
            string baddot;
            VSymEnt* okSymp = nullptr;
            VSymEnt* dotSymp;
            bool upward = false;
            if (nodep->dotted().empty()) {
                // Non-'super.' dotted reference
                dotSymp = m_ds.m_dotSymp;
            } else {
                // Start search at module, as a variable of same name under a subtask isn't a
                // relevant hit however a function under a begin/end is.  So we want begins, but
                // not the function
                dotSymp = m_curSymp;
            }
            if (nodep->classOrPackagep()) {  // Look only in specified package
                dotSymp = m_statep->getNodeSym(nodep->classOrPackagep());
                UINFO(8, indent() << "Override classOrPackage " << dotSymp);
            } else {
                if (nodep->inlinedDots() != "") {  // Correct for current post-inlined scope
                    dotSymp = findInlinedDotsSym(nodep, nodep->inlinedDots());
                }
                const int errorsBefore = V3Error::errorCount();
                dotSymp = m_statep->findDotted(nodep->fileline(), dotSymp, nodep->dotted(), baddot,
                                               okSymp, true, nullptr, &upward);  // Maybe nullptr
                // Indexes of signed types, decided as found (see V3LinkDot::wrapMarker), kept so
                if (nodep->dotted().find(V3LinkDot::wrapMarker()) != string::npos) {
                    nodep->dotted(dotSymp ? m_statep->dottedFound()
                                          : V3LinkDot::signedDotted(nodep->dotted()));
                }
                // A task or function of a hierarchical block is not a port, so not accessible,
                // and the block's library, which a run Verilating the blocks replaces it with,
                // declares none. Not if findDotted reported the path already, as for a path
                // into a block inside a block.
                if (dotSymp && !nodep->dotted().empty() && V3Error::errorCount() == errorsBefore
                    && errorHierNonPortFTask(nodep, dotSymp)) {
                    return;
                }
            }
            // Restricted 'with (id_list)': only id_list names bind into target class.
            // A 'super.' member, or a 'super.' call without arguments, binds in the base class
            if (m_randSymp && (nodep->argsp() || !superMemberOfThisRandomize(nodep->name()))
                && (!m_currentWithp || m_currentWithp->nameResolvesToTarget(nodep->name()))) {
                VSymEnt* const foundp = m_randSymp->findIdFlat(nodep->name());
                if (foundp && m_currentWithp) {
                    if (m_currentWithp->restricted()) {
                        m_restrictedNamesUsed.insert(nodep->name());
                    }
                    UINFO(9, indent() << "randomize-with fromSym " << foundp->nodep());
                    AstArg* argsp = nullptr;
                    if (nodep->argsp()) {
                        iterateAndNextNull(nodep->argsp());
                        argsp = nodep->argsp()->unlinkFrBackWithNext();
                    }
                    if (m_ds.m_dotPos != DP_NONE) m_ds.m_dotPos = DP_MEMBER;
                    AstLambdaArgRef* const lambdaRefp
                        = new AstLambdaArgRef{nodep->fileline(), "__Vrandwith_obj", false};
                    lambdaRefp->randomizeTarget(true);
                    AstNode* const newp = new AstMethodCall{
                        nodep->fileline(), lambdaRefp, VFlagChildDType{}, nodep->name(), argsp};
                    nodep->replaceWith(newp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    return;
                }
            }
            if ((first || m_ds.m_super) && nodep->name() == "randomize" && VN_IS(m_modp, Class)
                && !VN_IS(nodep->classOrPackagep(), Package)) {
                // need special handling to avoid falling back to std::randomize
                // Skip if classOrPackagep is a Package (i.e. std::randomize resolved earlier)
                // 'super.randomize()' is the built-in randomize() of this same object; link it
                // here too, as the base class has no randomize symbol to find
                VMemberMap memberMap;
                AstFunc* const randFuncp = V3Randomize::newRandomizeFunc(
                    memberMap, VN_AS(m_modp, Class), nodep->name(), true, true);
                nodep->taskp(randFuncp);
                nodep->classOrPackagep(VN_AS(m_modp, Class));
                m_curSymp = m_statep->insertBlock(m_curSymp, nodep->name(), randFuncp, m_modp);
                // Already linked to the class randomize function; skip findSymPrefixed
                // which may find std::randomize and overwrite classOrPackagep
                return;
            }
            VSymEnt* foundp
                = m_statep->findSymPrefixed(dotSymp, nodep->name(), baddot, first, !first);
            if (!foundp && dotSymp) foundp = connModportUnlistedFTask(nodep, dotSymp);
            // A simple name not found in the module, a package or $unit is a task or function
            // of a module above, which may differ in each instance (IEEE 1800-2023 23.8)
            if (!foundp && first && !m_ds.m_super && dotSymp && nodep->dotted().empty()
                && !nodep->classOrPackagep() && !VN_IS(m_modp, Class)) {
                foundp = m_statep->findUpwardFTask(dotSymp, nodep->name());
                upward = foundp;
                nodep->upward(upward);
                if (upward && !m_statep->forScopeCreation()) {
                    m_statep->markUpwardFTaskEscapes(m_modp, nodep->name());
                }
            }
            AstNodeFTask* const taskp = foundp ? VN_CAST(foundp->nodep(), NodeFTask) : nullptr;
            AstNodeModule* const taskModulep = foundp ? foundp->classOrPackagep() : nullptr;
            if (taskp && dotSymp) checkVirtIfaceRef(nodep, dotSymp, nodep->dotted(), taskp);
            // Ignore deferring linking of functions inside params of classes extending
            // parametric classes if referenced function can be linked in the first pass.
            if (!m_isParam || !taskp
                || (taskp->classMethod() && taskModulep && taskModulep->hasParameterList())) {
                if (m_insideClassExtParam && !(m_ds.m_disablep && !nodep->dotted().empty())) {
                    // The reference may point to a method declared in a super class, which is
                    // proved by a parameter. In such a case, it can't be linked at the first
                    // stage. Must not do any linking, because e.g. might find an extends of an
                    // upper class because the current class (under parent) isn't yet importing
                    // it's extended class symbols. A path of a disable names no such method.
                    return;
                }
                if (AstClass* const targetClassp
                    = dotSymp ? VN_CAST(dotSymp->nodep(), Class) : nullptr) {
                    if (m_extendsParam.count(targetClassp)) {
                        // Target class has parameterized extends not yet resolved.
                        // Its inherited symbols (e.g. static functions from the base class)
                        // aren't imported yet - defer to linkDotParamed.
                        return;
                    }
                }
            }

            if (taskp) {
                if (first) checkWildcardImportRef(nodep, foundp);
                if (staticAccess && !taskp->isStatic()) {
                    // TODO bug4077
                    // nodep->v3error("Static access to non-static task/function "
                    //                << taskp->prettyNameQ() << endl);
                }
                nodep->taskp(taskp);
                nodep->classOrPackagep(foundp->classOrPackagep());
                UINFO(7, indent() << "Resolved " << nodep);  // Also prints taskp
                if (upward && m_statep->forScopeCreation()) {
                    // An upwards call (IEEE 1800-2023 23.8) resolves to the task of this
                    // instance, but was typed with that of one instance, so the tasks of all
                    // instances of the calling module must have the same signature
                    const string key
                        = upwardRefKey(nodep->inlinedDots(), nodep->dotted(), nodep->name());
                    const AstNodeFTask*& firstTaskpr
                        = m_upwardFTasks.emplace(key, taskp).first->second;
                    if (firstTaskpr && !sameFTaskSignature(firstTaskpr, taskp)) {
                        nodep->v3warn(E_UNSUPPORTED,
                                      "Unsupported: Upwards reference to task/function "
                                          << nodep->prettyNameQ()
                                          << " with a different signature in each instance");
                        firstTaskpr = nullptr;  // Report once
                    } else if (firstTaskpr && !sameFTaskDefaults(firstTaskpr, taskp, nodep)) {
                        // V3Width supplied the defaults of one instance's task
                        nodep->v3warn(E_UNSUPPORTED,
                                      "Unsupported: Upwards reference to task/function "
                                          << nodep->prettyNameQ()
                                          << " using default argument values that differ in"
                                             " each instance");
                        firstTaskpr = nullptr;  // Report once
                    }
                }
            } else if (AstNodeSchema* const schemap
                       = foundp ? VN_CAST(foundp->nodep(), NodeSchema) : nullptr) {
                // V3Param might specialize the module a hierarchical reference is into, so link
                // a sequence or property after it. A let is substituted before V3Param.
                if (m_statep->forPrimary() && !nodep->dotted().empty() && !VN_IS(schemap, Let)) {
                    return;
                }
                AstArg* const argsp = nodep->argsp();
                if (argsp) argsp->unlinkFrBackWithNext();
                AstSchemaRef* const newp = new AstSchemaRef{nodep->fileline(), schemap,
                                                            foundp->classOrPackagep(), argsp};
                newp->dotted(nodep->dotted());
                nodep->replaceWith(newp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
            } else {
                // Note ParseRef has similar error handling/message output
                UINFO(7, indent() << "   ErrFtask curSymp=se" << cvtToHex(m_curSymp)
                                  << " dotSymp=se" << cvtToHex(dotSymp));
                const AstVar* const portVarp = dotSymp ? VN_CAST(dotSymp->nodep(), Var) : nullptr;
                const AstIfaceRefDType* const portRefp
                    = portVarp ? LinkDotState::ifaceRefFromArray(portVarp->subDTypep()) : nullptr;
                if (foundp && VN_IS(foundp->nodep(), Var) && nodep->noParens() && portRefp
                    && portRefp->connModport()) {
                    // A function of the interface, called without parentheses as it was linked
                    // before the port took the modport its connection names, whose port of the
                    // name hides it (IEEE 1800-2023 25.5.4)
                    AstVarXRef* const newp = new AstVarXRef{nodep->fileline(), nodep->name(),
                                                            nodep->dotted(), VAccess::READ};
                    nodep->replaceWith(newp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    iterate(newp);
                } else if (foundp) {
                    if (VN_IS(foundp->nodep(), Var) && m_ds.m_dotText == "" && m_ftaskp
                        && m_ftaskp->name() == foundp->nodep()->name()) {
                        // This is a recursive reference to the function itself, not to the var
                        nodep->taskp(m_ftaskp);
                        nodep->classOrPackagep(foundp->classOrPackagep());
                        UINFO(7, indent() << "Resolved recursive " << nodep);  // Also prints taskp
                    } else {
                        nodep->v3error("Found definition of '"
                                       << m_ds.m_dotText << (m_ds.m_dotText == "" ? "" : ".")
                                       << nodep->prettyName() << "'" << " as a "
                                       << foundp->nodep()->typeName()
                                       << " but expected a task/function");
                    }
                } else if (VN_IS(nodep, New) && !m_statep->forScopeCreation()) {
                    // Resolved in V3Width
                } else if ((nodep->name() == "pre_randomize" || nodep->name() == "post_randomize")
                           && dotSymp && VN_IS(dotSymp->nodep(), Class)) {
                    AstClass* const classp = VN_AS(dotSymp->nodep(), Class);
                    // Functions that might be defined by user, but if not, they get empty
                    // definitions within referenced class.
                    // TODO perhaps cleaner to add to symbol table up-front with
                    // a lambda to construct them on a reference.
                    AstFunc* const funcp = new AstFunc{nodep->fileline(), nodep->name()};
                    funcp->classMethod(true);
                    classp->addMembersp(funcp);
                    m_statep->insertBlock(dotSymp, nodep->name(), funcp, classp);
                    nodep->taskp(funcp);
                    nodep->classOrPackagep(classp);
                    UINFO(9, indent() << " Auto-made " << funcp);
                    return;
                } else if (dotSymp  // Else a dotted scope was not found, reported below
                           && isBuiltinClassMethod(nodep->name())) {
                    if (AstClass* const classp = VN_CAST(m_modp, Class)) {
                        // Don't overwrite if already resolved to a package (e.g. std::randomize)
                        if (!VN_IS(nodep->classOrPackagep(), Package))
                            nodep->classOrPackagep(classp);
                    } else if (nodep->name() == "randomize") {
                        // A std::randomize resolved in V3Width
                        nodep->classOrPackagep(v3Global.rootp()->stdPackagep());
                    } else {
                        nodep->v3error("Calling implicit class method "
                                       << nodep->prettyNameQ() << " without being under class");
                        nodep->replaceWith(new AstConst{nodep->fileline(), 0});
                        VL_DO_DANGLING(pushDeletep(nodep), nodep);
                        return;
                    }
                } else if (nodep->dotted() == "") {
                    if (nodep->pli()) {
                        if (v3Global.opt.bboxSys()) {
                            AstNode* newp;
                            if (VN_IS(nodep, FuncRef)) {
                                newp = new AstConst{nodep->fileline(), AstConst::All0{}};
                            } else {
                                AstNodeExpr* outp = nullptr;
                                while (AstArg* const argp = nodep->argsp()) {
                                    outp = AstNode::addNext(outp, argp->exprp()->unlinkFrBack());
                                    VL_DO_DANGLING(pushDeletep(argp->unlinkFrBack()), argp);
                                }
                                newp = new AstSysIgnore{nodep->fileline(), outp};
                                newp->dtypep(nodep->dtypep());
                            }
                            nodep->replaceWith(newp);
                            VL_DO_DANGLING(pushDeletep(nodep), nodep);
                            return;
                        } else {
                            VSpellCheck speller;
                            V3Parse::candidatePli(&speller);
                            const string suggest = speller.bestCandidateMsg(nodep->prettyName());
                            nodep->v3error(
                                "Unsupported or unknown PLI call: "
                                << nodep->prettyNameQ() << '\n'
                                << (suggest.empty() ? "" : nodep->warnMore() + suggest));
                        }
                    } else {
                        const string suggest = m_statep->suggestSymFallback(
                            dotSymp, nodep->name(), LinkNodeMatcherFTask{});
                        nodep->v3error("Can't find definition of task/function: "
                                       << nodep->prettyNameQ() << '\n'
                                       << (suggest.empty() ? "" : nodep->warnMore() + suggest));
                    }
                } else if (resolveAfterParam()) {
                    // Link after V3Param
                } else {
                    const string suggest = m_statep->suggestSymFallback(dotSymp, nodep->name(),
                                                                        LinkNodeMatcherFTask{});
                    nodep->v3error("Can't find definition of "
                                   << AstNode::prettyNameQ(baddot) << " in dotted task/function: '"
                                   << nodep->dotted() + "." + nodep->prettyName() << "'\n"
                                   << (suggest.empty() ? "" : nodep->warnMore() + suggest) << '\n'
                                   << nodep->warnContextPrimary()
                                   << okSymp->cellErrorScopes(nodep));
                }
            }
        }
    }
    // A dotted reference ending in an interface array select denotes the element, so the
    // path is already resolved and need not wait for V3Param
    static bool isIfaceElemSelect(const AstSelBit* nodep) {
        const AstNodeExpr* fromp = nodep->fromp();
        while (const AstSelBit* const selp = VN_CAST(fromp, SelBit)) fromp = selp->fromp();
        const AstVarXRef* const xrefp = VN_CAST(fromp, VarXRef);
        return xrefp && xrefp->varp() && xrefp->varp()->isIfaceRef();
    }
    void visit(AstSelBit* nodep) override {
        if (nodep->user3SetOnce()) return;
        LINKDOT_VISIT_START();
        const bool dotFinal = m_ds.m_dotPos == DP_FINAL;
        iterateAndNextNull(nodep->fromp());
        // A dotted reference ending in an element of an interface array: the instance array
        // resolved to its variable, leaving a scope position; select from it, as when not dotted
        if (dotFinal && m_ds.m_dotPos == DP_SCOPE && VN_IS(nodep->fromp(), VarXRef)) {
            m_ds.m_dotPos = DP_FINAL;
        }
        if (m_ds.m_unresolvedClass) {
            UASSERT_OBJ(m_ds.m_dotPos != DP_SCOPE && m_ds.m_dotPos != DP_FIRST, nodep,
                        "Object of unresolved class on scope position in dotted reference");
            // The index does not depend on the class, and V3Param must see its class references
            symIterateNull(nodep->bitp(), m_curSymp);
            return;
        }
        if (m_ds.m_dotPos == DP_SCOPE
            || m_ds.m_dotPos
                   == DP_FIRST) {  // Already under dot, so this is {modulepart} DOT {modulepart}
            UINFO(9, indent() << "deferring until after a V3Param pass: " << nodep);
            m_ds.m_dotText += "__BRA__??__KET__";
            m_ds.m_unresolvedCell = true;
            // And pass up m_ds.m_dotText
        }
        // Pass dot state down to only fromp()
        iterateAndNextNull(nodep->fromp());
        symIterateNull(nodep->bitp(), m_curSymp);
        if (m_ds.m_unresolvedCell && (m_ds.m_dotPos == DP_SCOPE || m_ds.m_dotPos == DP_FIRST)
            && !(dotFinal && isIfaceElemSelect(nodep))) {
            AstNodeExpr* const exprp = nodep->bitp()->unlinkFrBack();
            if (AstCellArrayRef* const fromArrRefp = VN_CAST(nodep->fromp(), CellArrayRef)) {
                // Multi-dim iface array access: append this select to the existing chain
                fromArrRefp->addSelp(exprp);
                AstCellArrayRef* const movedp = fromArrRefp->unlinkFrBack();
                nodep->replaceWith(movedp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
            } else {
                AstCellArrayRef* const newp
                    = new AstCellArrayRef{nodep->fileline(), nodep->fromp()->name(), exprp};
                nodep->replaceWith(newp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
            }
        }
    }
    void visit(AstNodePreSel* nodep) override {
        // Excludes simple AstSelBit, see above
        if (nodep->user3SetOnce()) return;
        LINKDOT_VISIT_START();
        if (m_ds.m_dotPos == DP_SCOPE
            || m_ds.m_dotPos
                   == DP_FIRST) {  // Already under dot, so this is {modulepart} DOT {modulepart}
            nodep->v3error("Syntax error: Range ':', '+:' etc are not allowed in the instance "
                           "part of a dotted reference");
            m_ds.m_dotErr = true;
            return;
        }
        AstNodeDType* packedArrayDtp = nullptr;  // Datatype reference for packed array
        {
            VL_RESTORER(m_packedArrayDtp);
            iterateAndNextNull(nodep->fromp());
            symIterateNull(nodep->rhsp(), m_curSymp);
            symIterateNull(nodep->thsp(), m_curSymp);

            if (m_packedArrayDtp) {
                AstRange* const newRangep
                    = new AstRange(nodep->fileline(), nodep->rhsp()->unlinkFrBack(),
                                   nodep->thsp()->unlinkFrBack());
                AstPackArrayDType* newArrayTypep
                    = new AstPackArrayDType(nodep->fileline(), m_packedArrayDtp, newRangep);
                newArrayTypep->childDTypep(m_packedArrayDtp);
                newArrayTypep->refDTypep(nullptr);
                if (VN_IS(nodep->backp(), SelExtract)) {
                    packedArrayDtp = newArrayTypep;
                } else {
                    replaceWithCheckBreak(nodep, newArrayTypep);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                }
            }
        }

        if (packedArrayDtp) m_packedArrayDtp = packedArrayDtp;
    }
    void visit(AstMemberRef* nodep) override {
        // checkNoDot not appropriate, can be under a dot
        LINKDOT_VISIT_START();
        iterateChildren(nodep);
    }
    void visit(AstGenBlock* nodep) override {
        VL_RESTORER(m_inGenBlock);
        m_inGenBlock = true;
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        checkNoDot(nodep);
        {
            VL_RESTORER(m_curSymp);
            VL_RESTORER(m_genBlockp);
            VL_RESTORER_COPY(m_ds);
            if (nodep->name() != "") {
                m_ds.m_dotSymp = m_curSymp = m_statep->getNodeSym(nodep);
                m_genBlockp = nodep;
                UINFO(5, indent() << "cur=se" << cvtToHex(m_curSymp));
            }
            iterateChildren(nodep);
        }
        UINFO(5, indent() << "cur=se" << cvtToHex(m_curSymp));
    }
    void visit(AstGenFor* nodep) override {
        LINKDOT_VISIT_START();
        {
            // The loop generate scheme is outside the scope of the generate block
            VL_RESTORER(m_curSymp);
            VL_RESTORER_COPY(m_ds);
            m_ds.m_dotSymp = m_curSymp = m_statep->getNodeSym(nodep);
            iterateAndNextNull(nodep->initsp());
            iterateAndNextNull(nodep->condp());
            iterateAndNextNull(nodep->incsp());
        }
        iterateAndNextNull(nodep->itemsp());
    }
    void visit(AstNodeBlock* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        checkNoDot(nodep);
        {
            VL_RESTORER(m_curSymp);
            VL_RESTORER_COPY(m_ds);
            VL_RESTORER(m_exportBodyp);
            if (const LinkDotState::ExportBody* const bodyp = m_statep->exportBody(nodep)) {
                m_exportBodyp = bodyp;
            }
            if (nodep->name() != "") {
                m_ds.m_dotSymp = m_curSymp = m_statep->getNodeSym(nodep);
                UINFO(5, indent() << "cur=se" << cvtToHex(m_curSymp));
            }
            iterateChildren(nodep);
        }
        UINFO(5, indent() << "cur=se" << cvtToHex(m_curSymp));
    }
    void visit(AstNodeFTask* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        checkNoDot(nodep);
        if (nodep->isExternDef() && !nodep->didProto()) {
            nodep->didProto(true);
            if (const AstNodeFTask* const protop = resolveExternSpecifiers(nodep, m_curSymp)) {
                // AstTask is a task or void function; a task versus a non-void function is
                // reported by V3Width as a return data type mismatch
                if (VN_IS(protop, Task) && VN_IS(nodep, Task)
                    && protop->verilogTask() != nodep->verilogTask()) {
                    protop->v3warn(PROTOTYPEMIS,
                                   "In prototype for "
                                       << nodep->prettyNameQ() << ", prototype is a "
                                       << (protop->verilogTask() ? "task" : "function")
                                       << " but out-of-block declaration is a "
                                       << (nodep->verilogTask() ? "task" : "function")
                                       << " (IEEE 1800-2023 8.24)\n"
                                       << protop->warnContextPrimary() << '\n'
                                       << nodep->warnOther()
                                       << "... Location of out-of-block declaration\n"
                                       << nodep->warnContextSecondary());
                }
                // Always add an FUNC_RETURN_PROTO even if task, so we can locate the prototype
                nodep->addDeclsp(new AstAttrOf{protop->fileline(), VAttrType::FUNC_RETURN_PROTO,
                                               protop->fvarp()
                                                   ? protop->fvarp()->subDTypep()->cloneTree(false)
                                                   : new AstVoidDType{protop->fileline()}});
                // Directions are checked here; V3Width checks the argument count and data types
                std::vector<const AstVar*> declPorts;
                for (AstNode* const declp : nodep->declspList()) {
                    const AstVar* const portp = VN_CAST(declp, Var);
                    if (portp && portp->isIO() && !portp->isFuncReturn()) {
                        declPorts.push_back(portp);
                    }
                }
                size_t argn = 0;
                for (AstNode* const declp : protop->declspList()) {
                    const AstVar* const portp = VN_CAST(declp, Var);
                    if (!portp || portp->isFuncReturn()) continue;
                    AstAttrOf* const attrp
                        = new AstAttrOf{protop->fileline(), VAttrType::FUNC_ARG_PROTO,
                                        portp->subDTypep()->cloneTree(false)};
                    attrp->name(portp->name());
                    nodep->addDeclsp(attrp);
                    if (argn < declPorts.size()
                        && portp->direction() != declPorts[argn]->direction()) {
                        const AstVar* const declPortp = declPorts[argn];
                        portp->v3warn(PROTOTYPEMIS,
                                      "In prototype for "
                                          << nodep->prettyNameQ() << ", argument "
                                          << portp->prettyNameQ() << " direction '"
                                          << portp->direction().verilogKwd()
                                          << "' does not match out-of-block declaration's"
                                             " direction '"
                                          << declPortp->direction().verilogKwd()
                                          << "' (IEEE 1800-2023 8.24)\n"
                                          << portp->warnContextPrimary() << '\n'
                                          << declPortp->warnOther()
                                          << "... Location of out-of-block declaration\n"
                                          << declPortp->warnContextSecondary());
                    }
                    ++argn;
                }
            } else {
                nodep->v3error("extern not found that declares " + nodep->prettyNameQ());
            }
        }
        if (nodep->isExternProto()) {
            if (!m_curSymp->findIdFallback(nodep->name())) {
                nodep->v3warn(PROTOTYPEMIS,
                              "Definition not found for extern prototype " + nodep->prettyNameQ());
            }
        }
        VL_RESTORER(m_curSymp);
        VL_RESTORER(m_ftaskp);
        VL_RESTORER(m_explicitSuperNewp);
        {
            m_ftaskp = nodep;
            m_ds.m_dotSymp = m_curSymp = m_statep->getNodeSym(nodep);
            const bool isNew = nodep->name() == "new";
            if (isNew) m_explicitSuperNewp = nullptr;
            iterateChildren(nodep);
            if (isNew) {
                const AstClassExtends* const classExtendsp = VN_AS(m_modp, Class)->extendsp();
                if (m_explicitSuperNewp && !m_explicitSuperNewp->isImplicit() && classExtendsp
                    && classExtendsp->argsp()) {
                    m_explicitSuperNewp->v3error(
                        "Explicit super.new not allowed with class "
                        "extends arguments (IEEE 1800-2023 8.17)\n"
                        << m_explicitSuperNewp->warnMore() << "... Suggest remove super.new\n"
                        << m_explicitSuperNewp->warnContextPrimary() << '\n'
                        << classExtendsp->argsp()->warnOther()
                        << "... Location of extends argument(s)\n"
                        << classExtendsp->argsp()->warnContextSecondary());
                }
                if (classExtendsp && classExtendsp->classOrNullp()) {
                    if (!m_explicitSuperNewp && m_statep->forParamed()
                        && !VN_AS(classExtendsp->childDTypep()->skipRefp(), ClassRefDType)
                                ->classp()
                                ->isInterfaceClass()) {
                        AstNodeStmt* const superNewp
                            = addImplicitSuperNewCall(VN_AS(nodep, Func), classExtendsp);
                        UINFO(9, "created super new " << superNewp);
                        iterate(superNewp);
                    }
                }
            }
        }
        m_ds.m_dotSymp = VL_RESTORER_PREV(m_curSymp);
    }
    void visit(AstNodeSchema* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        checkNoDot(nodep);
        symIterateChildren(nodep, m_statep->getNodeSym(nodep));
    }
    void visit(AstSchemaRef* nodep) override {
        // Resolved when created, perhaps as the RHS of a dot, but the arguments are relinked on
        // each pass, as V3Param might have changed what they refer to
        LINKDOT_VISIT_START();
        symIterateChildren(nodep, m_curSymp);
    }
    void visit(AstForeach* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        checkNoDot(nodep);
        symIterateChildren(nodep, m_statep->getNodeSym(nodep));
    }
    void visit(AstConstraintForeach* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        checkNoDot(nodep);
        symIterateChildren(nodep, m_statep->getNodeSym(nodep));
    }
    void visit(AstRandSequence* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        checkNoDot(nodep);
        if (!nodep->start().empty())
            nodep->prodp(findProd(nodep, m_statep->getNodeSym(nodep), nodep->start()));
        symIterateChildren(nodep, m_statep->getNodeSym(nodep));
    }
    void visit(AstRSProd* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        checkNoDot(nodep);
        symIterateChildren(nodep, m_statep->getNodeSym(nodep));
    }
    void visit(AstRSProdItem* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        checkNoDot(nodep);
        nodep->prodp(findProd(nodep, m_curSymp, nodep->name()));
        iterateChildren(nodep);
    }
    void visit(AstCoverWith* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        checkNoDot(nodep);
        iterateAndNextNull(nodep->subp());
        // The type of 'item' is that of the coverpoint expression, which may name 'item' too
        iterateAndNextNull(nodep->itemp()->childDTypep());
        VL_RESTORER(m_curSymp);
        m_ds.m_dotSymp = m_curSymp = m_statep->getNodeSym(nodep);
        iterateAndNextNull(nodep->itemp());
        iterateAndNextNull(nodep->filterp());
        m_ds.m_dotSymp = VL_RESTORER_PREV(m_curSymp);
    }
    void visit(AstCoverCrossWith* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        checkNoDot(nodep);
        iterateAndNextNull(nodep->selectp());
        iterateAndNextNull(nodep->countp());
        // The type of a cross item is that of its coverpoint's expression, which may name items
        iterateAndNextNull(nodep->varsp());
        VL_RESTORER(m_curSymp);
        m_ds.m_dotSymp = m_curSymp = m_statep->getNodeSym(nodep);
        iterateAndNextNull(nodep->filterp());
        m_ds.m_dotSymp = VL_RESTORER_PREV(m_curSymp);
    }
    void visit(AstWith* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        checkNoDot(nodep);
        if (m_ds.m_unresolvedClass) {
            // Linked after V3Param, except the references to classes it specializes
            VL_RESTORER(m_curSymp);
            m_curSymp = m_statep->getNodeSym(nodep);
            nodep->foreach([this](AstClassOrPackageRef* refp) {
                if (!refp->paramsp() || refp->classOrPackageNodep()) return;
                VL_RESTORER_COPY(m_ds);
                m_ds.init(m_curSymp);
                iterate(refp);
            });
            return;
        }
        VL_RESTORER(m_curSymp);
        VL_RESTORER(m_currentWithp);
        VL_RESTORER_COPY(m_restrictedNamesUsed);
        {
            m_ds.m_dotSymp = m_curSymp = m_statep->getNodeSym(nodep);
            m_currentWithp = nodep;
            // Validate the identifier_list once per AstWith (m_validated travels
            // with cloneTree, so cloned witnesses skip the redundant check).
            const bool firstVisit = !nodep->validated();
            if (firstVisit) {
                nodep->validated(true);
                m_restrictedNamesUsed.clear();
                // IEEE 1800-2023 18.7: each name in the identifier_list must designate
                // a member of the randomize() target class.
                if (nodep->restricted() && m_randSymp) {
                    for (const std::string& n : nodep->restrictedNames()) {
                        if (!m_randSymp->findIdFlat(n)) {
                            nodep->v3error("Identifier '"
                                           << n
                                           << "' in 'with (...)' identifier list is not a"
                                              " member of the randomize() target class"
                                              " (IEEE 1800-2023 18.7)");
                            m_restrictedNamesUsed.insert(n);
                        }
                    }
                }
            }
            iterateChildren(nodep);
            // Flag names that the user listed but never referenced in the constraint.
            if (firstVisit && nodep->restricted()) {
                for (const std::string& n : nodep->restrictedNames()) {
                    if (!m_restrictedNamesUsed.count(n)) {
                        nodep->v3warn(UNUSED, "Identifier '"
                                                  << n
                                                  << "' in 'with (...)' identifier list is"
                                                     " not referenced in the constraint"
                                                     " block");
                    }
                }
            }
        }
        m_ds.m_dotSymp = VL_RESTORER_PREV(m_curSymp);
    }
    void visit(AstLambdaArgRef* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        // No checknodot(nodep), visit(AstScope) will check for LambdaArgRef
        iterateChildren(nodep);
    }
    void visit(AstClassExtends* nodep) override {
        // Resolve the symbol and get the class.
        // If it is a parameterized case, the class will be resolved after V3Param.cpp
        if (nodep->user3SetOnce()) return;
        // If the class is resolved, there is nothing more to do
        if (nodep->classOrNullp()) return;
        LINKDOT_VISIT_START();
        if (m_statep->forPrimary()) {
            if (nodep->childDTypep()) return;
            AstNode* cprp = nodep->classOrPkgsp();
            VSymEnt* lookSymp = m_curSymp;
            if (AstDot* const dotp = VN_CAST(cprp, Dot)) {
                dotp->user3(true);
                if (AstClassOrPackageRef* lookNodep = VN_CAST(dotp->lhsp(), ClassOrPackageRef)) {
                    iterate(lookNodep);
                    cprp = dotp->rhsp();
                    VSymEnt* const foundp = m_statep->resolveClassOrPackage(
                        lookSymp, lookNodep, true, false, nodep->verilogKwd());
                    if (!foundp) {
                        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                        return;
                    }
                    UASSERT_OBJ(lookNodep->classOrPackageSkipp(), nodep, "Bad package link");
                    lookSymp = m_statep->getNodeSym(lookNodep->classOrPackageSkipp());
                } else {
                    dotp->lhsp()->v3error("Attempting to extend"  // LCOV_EXCL_LINE
                                          " using non-class under dot");
                }
            }
            AstClassOrPackageRef* const cpackagerefp = VN_CAST(cprp, ClassOrPackageRef);
            if (VL_UNCOVERABLE(!cpackagerefp)) {
                // Linking the extend gives an error before this is hit
                nodep->v3error("Attempting to extend using non-class");  // LCOV_EXCL_LINE
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                return;
            }
            VSymEnt* const foundp = m_statep->resolveClassOrPackage(lookSymp, cpackagerefp, true,
                                                                    true, nodep->verilogKwd());
            if (!foundp) {
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                return;
            }
            if (AstClass* const classp = VN_CAST(foundp->nodep(), Class)) {
                AstPin* paramsp = cpackagerefp->paramsp();
                if (paramsp) {
                    paramsp = paramsp->cloneTree(true);
                    nodep->parameterized(true);
                }
                nodep->childDTypep(new AstClassRefDType{nodep->fileline(), classp, paramsp});
                // Link pins
                iterate(nodep->childDTypep());
            } else if (AstParamTypeDType* const paramp
                       = VN_CAST(foundp->nodep(), ParamTypeDType)) {
                if (nodep->isImplements() || VN_AS(m_modp, Class)->isInterfaceClass()) {
                    nodep->v3error("Type parameter "
                                   << paramp->prettyNameQ() << " cannot be "
                                   << (nodep->isImplements() ? "implemented by a class"
                                                             : "extended by an interface class")
                                   << " (IEEE 1800-2023 8.26.4).");
                    VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                    return;
                }
                AstRefDType* const refParamp = new AstRefDType{nodep->fileline(), paramp->name()};
                refParamp->refDTypep(paramp);
                nodep->childDTypep(refParamp);
                nodep->parameterized(true);
            } else if (AstTypedef* const typedefp = VN_CAST(foundp->nodep(), Typedef)) {
                AstNodeDType* const unwrappedp = typedefp->subDTypep()->skipRefp();
                if (AstClassRefDType* const classRefp = VN_CAST(unwrappedp, ClassRefDType)) {
                    AstPin* paramsp = cpackagerefp->paramsp();
                    if (!paramsp && classRefp->paramsp()) {
                        // No explicit #(...) on extends clause; carry over the
                        // typedef's type-parameter pins so V3Param sees them.
                        paramsp = classRefp->paramsp()->cloneTree(true);
                        nodep->parameterized(true);
                    } else if (paramsp) {
                        paramsp = paramsp->cloneTree(true);
                        nodep->parameterized(true);
                    }
                    nodep->childDTypep(
                        new AstClassRefDType{nodep->fileline(), classRefp->classp(), paramsp});
                    iterate(nodep->childDTypep());
                } else {
                    nodep->v3warn(E_UNSUPPORTED,
                                  "Unsupported: " << foundp->nodep()->prettyTypeNameQ()
                                                  << " in 'class extends'");
                    return;
                }
            } else {
                nodep->v3warn(E_UNSUPPORTED, "Unsupported: " << foundp->nodep()->prettyTypeNameQ()
                                                             << " in 'class extends'");
                return;
            }
            if (!nodep->childDTypep()) nodep->v3error("Attempting to extend using non-class");
            nodep->classOrPkgsp()->unlinkFrBack()->deleteTree();
        } else {
            // Probably a parameter
            if (AstRefDType* const refp = VN_CAST(nodep->childDTypep(), RefDType)) {
                if (AstClassRefDType* classRefp = VN_CAST(refp->skipRefp(), ClassRefDType)) {
                    // Resolved to a class reference.
                    refp->replaceWith(classRefp->cloneTree(false));
                    VL_DO_DANGLING(pushDeletep(refp), refp);
                } else {
                    // Unable to resolve the ref type to a class reference.
                    // Get the value of type parameter passed to the class instance,
                    // to print the helpful error message.
                    const AstNodeDType* typep = refp->refDTypep();
                    while (true) {
                        if (const AstParamTypeDType* const atypep
                            = VN_CAST(typep, ParamTypeDType)) {
                            typep = atypep->subDTypep();
                            continue;
                        }
                        if (const AstRequireDType* const atypep = VN_CAST(typep, RequireDType)) {
                            typep = atypep->subDTypep();
                            continue;
                        }
                        break;
                    }
                    typep->v3error("Attempting to extend using non-class");
                }
            }
        }
    }
    // Complete inheritance before visiting any class bodies. A superclass may contain a
    // nested class deriving from this class, so visiting it before importing symbols would
    // expose an incomplete inherited scope.
    void resolveClassInheritance(AstClass* const nodep) {
        if (!m_classInheritanceResolved.emplace(nodep).second) return;
        VL_RESTORER_COPY(m_ds);
        VL_RESTORER(m_curSymp);
        VL_RESTORER(m_modSymp);
        VL_RESTORER(m_modp);
        VL_RESTORER(m_insideClassExtParam);
        VL_RESTORER(m_inClassHeader);
        m_inClassHeader = false;
        m_ds.init(m_statep->getNodeSym(nodep));
        m_curSymp = m_modSymp = m_ds.m_dotSymp;
        m_modp = nodep;
        // Definitions may follow nested classes in the member list. Their declaration
        // specifiers must be available before inherited methods are imported or checked.
        for (AstNode* const memberp : nodep->memberspList()) {
            if (AstNodeFTask* const ftaskp = VN_CAST(memberp, NodeFTask)) {
                if (ftaskp->isExternDef() && !ftaskp->didProto()) {
                    resolveExternSpecifiers(ftaskp, m_curSymp);
                }
            }
        }
        m_insideClassExtParam = nodep->isCovergroup() && nodep->covergroupEnclosingClassp()
                                && m_extendsParam.count(nodep->covergroupEnclosingClassp());
        int next = 0;
        for (AstClassExtends* cextp = nodep->extendsp(); cextp;
             cextp = VN_AS(cextp->nextp(), ClassExtends)) {
            // Replace abstract reference with hard pointer
            // Will need later resolution when deal with parameters
            if (++next == 2 && !nodep->isInterfaceClass() && !cextp->isImplements()) {
                cextp->v3error("Multiple inheritance illegal on non-interface classes"
                               " (IEEE 1800-2023 8.13)");
            }
            m_inClassHeader = true;
            iterate(cextp);
            m_inClassHeader = false;
            if (m_statep->forPrimary()) {
                if (cextp->parameterized()) {
                    // Parameters in extends statement.
                    // The class can't be resolved in the current pass.
                    m_extendsParam.insert(nodep);
                    m_insideClassExtParam = true;
                }
                if (AstClassRefDType* const classRefp
                    = VN_CAST(cextp->childDTypep(), ClassRefDType)) {
                    AstClass* const classp = classRefp->classp();
                    if (classp != nodep) resolveClassInheritance(classp);
                    if (m_extendsParam.find(classp) != m_extendsParam.end()) {
                        // One of its super classes has parameters in extends statement.
                        // Some links may not be resolved in the first pass.
                        m_extendsParam.insert(nodep);
                        m_insideClassExtParam = true;
                    }
                }
            }

            if (AstClass* const baseClassp = cextp->classOrNullp()) {
                // Must be here instead of in LinkDotParam to handle
                // "class (type T) extends T".
                if (baseClassp == nodep) {
                    cextp->v3error("Attempting to extend class " << nodep->prettyNameQ()
                                                                 << " from itself");
                } else if (extendsClass(baseClassp, nodep)) {
                    cextp->v3error("Attempting to extend class "
                                   << nodep->prettyNameQ() << " from " << baseClassp->prettyNameQ()
                                   << ", which circularly inherits from it");
                } else if (cextp->isImplements() && !baseClassp->isInterfaceClass()) {
                    cextp->v3error("Attempting to implement from non-interface class "
                                   << baseClassp->prettyNameQ() << '\n'
                                   << "... Suggest use 'extends'");
                } else if (!cextp->isImplements() && nodep->isInterfaceClass()
                           && !baseClassp->isInterfaceClass()) {
                    cextp->v3error("Interface class " << nodep->prettyNameQ()
                                                      << " attempts to extend non-interface class "
                                                      << baseClassp->prettyNameQ()
                                                      << " (IEEE 1800-2023 8.26.2).");
                } else if (!cextp->isImplements() && !nodep->isInterfaceClass()
                           && baseClassp->isInterfaceClass()) {
                    cextp->v3error("Attempting to extend from interface class "
                                   << baseClassp->prettyNameQ() << '\n'
                                   << "... Suggest use 'implements'");
                } else if (baseClassp->isInterfaceClass()
                           && baseClassp->declTokenNum() < cextp->fileline()->tokenNum()
                           && cextp->fileline()->tokenNum() < baseClassp->fileline()->tokenNum()) {
                    // Forward typedef (it lowered declTokenNum) < use < declaration
                    cextp->v3error("Interface class "
                                   << baseClassp->prettyNameQ() << " is "
                                   << (cextp->isImplements() ? "implemented" : "extended")
                                   << " through a forward typedef, before its declaration"
                                      " (IEEE 1800-2023 8.26.4)\n"
                                   << cextp->warnContextPrimary() << '\n'
                                   << baseClassp->warnOther() << "... Location of declaration\n"
                                   << baseClassp->warnContextSecondary());
                }
                baseClassp->isExtended(true);
                nodep->isExtended(true);
                resolveClassInheritance(baseClassp);
                if (!cextp->isImplements()) {
                    m_curSymp->importFromClass(m_statep->getNodeSym(baseClassp));
                }
            }
        }
    }
    void visit(AstClass* nodep) override {
        if (nodep->dead() || nodep->user3SetOnce()) return;
        // A class template V3Param kept after an error is not elaborated, so not linked
        if (!m_statep->forPrimary() && nodep->hasGParam()) return;
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        checkNoDot(nodep);
        resolveClassInheritance(nodep);
        VL_RESTORER(m_curSymp);
        VL_RESTORER(m_modSymp);
        VL_RESTORER(m_modp);
        VL_RESTORER_COPY(m_ifClassImpNames);
        VL_RESTORER_COPY(m_ifForwards);
        VL_RESTORER(m_insideClassExtParam);
        VL_RESTORER(m_inGenBlock);
        VL_RESTORER(m_inClassHeader);
        {
            m_inClassHeader = false;
            // A class in a generate block is revisited from outside it, see revisitLater
            if (m_inGenBlock) m_genClassps.emplace(nodep);
            m_inGenBlock = m_genClassps.count(nodep);
            m_ifClassImpNames.clear();
            m_ifForwards.clear();
            m_ds.init(m_curSymp);
            m_insideClassExtParam
                = m_extendsParam.count(nodep)
                  || (nodep->isCovergroup() && nodep->covergroupEnclosingClassp()
                      && m_extendsParam.count(nodep->covergroupEnclosingClassp()));
            // Until overridden by a SCOPE
            m_ds.m_dotSymp = m_curSymp = m_modSymp = m_statep->getNodeSym(nodep);
            m_modp = nodep;
            // Link base-class method prototypes before checking inherited implementations.
            for (AstClassExtends* const cextp : nodep->extendspList()) {
                if (AstClassRefDType* const classRefp
                    = VN_CAST(cextp->childDTypep(), ClassRefDType)) {
                    iterate(classRefp->classp());
                }
            }
            m_ds.m_dotSymp = m_curSymp;
            // Checked once every class is linked, so once the base class typedefs resolve
            if (m_statep->forParamed() && !nodep->hidableScopes().empty()) {
                m_hidableClasses.push_back(nodep);
            }
            // Check implementations of inherited pure methods once all inherited members are
            // known, which is after V3Param if a base class is parameterized. The first pass
            // decides once; the flag is copied to the classes V3Param clones.
            if (m_statep->forPrimary()) nodep->implChecksDeferred(m_insideClassExtParam);
            if (nodep->implChecksDeferred() ? m_statep->forParamed() : m_statep->forPrimary()) {
                for (AstClassExtends* const cextp : nodep->extendspList()) {
                    AstClass* const baseClassp = cextp->classOrNullp();
                    if (!baseClassp) continue;  // Not a class after an error
                    importDerivedClass(nodep, m_statep->getNodeSym(baseClassp), baseClassp);
                }
            }

            iterateChildren(nodep);
            for (const auto& itr : m_ifForwards) {
                const VSymEnt* const implSymp = itr.second;
                addInterfaceForward(nodep, VN_AS(implSymp->nodep(), NodeFTask),
                                    VN_AS(implSymp->parentp()->nodep(), Class));
            }
        }
        // V3Width when determines types needs to find enum values and such
        // so add members pointing to appropriate enum values
        {
            VMemberMap memberMap;
            for (VSymEnt::const_iterator it = m_curSymp->begin(); it != m_curSymp->end(); ++it) {
                AstNode* const itemp = it->second->nodep();
                if (!memberMap.findMember(nodep, it->first)) {
                    if (AstEnumItem* const aitemp = VN_CAST(itemp, EnumItem)) {
                        AstEnumItemRef* const newp = new AstEnumItemRef{
                            aitemp->fileline(), aitemp, it->second->classOrPackagep()};
                        UINFO(8, indent()
                                     << "Class import noderef '" << it->first << "' " << newp);
                        nodep->addMembersp(newp);
                        memberMap.insert(nodep, newp);
                    }
                }
            }
        }
        m_ds.m_dotSymp = VL_RESTORER_PREV(m_curSymp);
    }

    // Collect the ClassOrPackageRefs in a chained scope operand in source order.
    // The grammar builds a scope operand only from packageClassScopeItem, which
    // always yields a ClassOrPackageRef, nested in Dots, so nothing else appears.
    static void collectScopeRefs(AstNode* nodep, std::vector<AstClassOrPackageRef*>& refps) {
        if (AstClassOrPackageRef* const refp = VN_CAST(nodep, ClassOrPackageRef)) {
            refps.push_back(refp);
            return;
        }
        AstDot* const dotp = VN_CAST(nodep, Dot);
        UASSERT_OBJ(dotp, nodep, "Non-scope node in package/class scope operand");
        collectScopeRefs(dotp->lhsp(), refps);
        collectScopeRefs(dotp->rhsp(), refps);
    }

    // Resolve a chained class-scope operand (`pkg::outer::inner` in
    // `pkg::outer::inner::t`) and reduce it to its innermost ClassOrPackageRef.
    // Returns false if resolution is deferred or a segment could not be resolved.
    bool reduceScopeDot(AstRefDType* nodep, AstDot* scopeDotp) {
        std::vector<AstClassOrPackageRef*> refps;
        collectScopeRefs(scopeDotp, refps);

        VSymEnt* scopeSymp = m_ds.m_dotSymp;
        for (size_t i = 0; i < refps.size(); ++i) {
            AstClassOrPackageRef* const refp = refps[i];
            if (!refp->classOrPackageSkipp() && !refp->classOrPackageNodep()) {
                // As for a single qualifier, a later parameterized segment needs the first
                // resolved now
                const bool specialization
                    = i == 0 && m_statep->forPrimary()
                      && std::any_of(refps.begin() + 1, refps.end(),
                                     [](const AstClassOrPackageRef* const segp) {
                                         return segp->paramsp() != nullptr;
                                     });
                bool hidable = false;
                const VSymEnt* const foundp = m_statep->resolveClassOrPackage(
                    scopeSymp, refp, i == 0, false, "class/package reference", false,
                    specialization ? &m_extendsParam : nullptr,
                    specialization ? &hidable : nullptr);
                if (hidable) recordHidableScope(refp, scopeSymp, foundp, false);
                if (!foundp) return false;  // Error already reported
            }
            if (m_statep->forPrimary() && isParamedClassRef(refp)) {
                // Preserve parameter pins even when specialization occurs deeper in the chain.
                iterate(scopeDotp);
                return false;
            }
            AstTypedef* const tdefp = VN_CAST(refp->classOrPackageNodep(), Typedef);
            if (tdefp && (tdefp->isHideLocal() || tdefp->isHideProtected())) {
                // Keep restricted qualifiers for access checks after class specialization.
                if (m_statep->forPrimary()) return false;
                const VSymEnt* const symp = m_statep->getNodeSym(tdefp);
                V3Class::checkMemberAccess(refp, tdefp, VN_CAST(symp->classOrPackagep(), Class),
                                           VN_CAST(m_modp, Class));
            }
            if (i + 1 == refps.size()) break;
            // A middle segment that resolved to a node with no reachable module
            // (e.g. a typedef alias of a not-yet-specialized parameterized class)
            // gives nothing to look the next segment up in.
            AstNodeModule* const modp = refp->classOrPackageSkipp();
            if (!modp) {
                refp->v3warn(E_UNSUPPORTED, "Unsupported: Multiple '::' package/class reference");
                return false;
            }
            if (AstClass* const classp = VN_CAST(modp, Class)) {
                if (!m_statep->forPrimary()) classExtendImport(classp);
            }
            scopeSymp = m_statep->getNodeSym(modp);
        }
        AstClassOrPackageRef* const innerp = refps.back();
        innerp->unlinkFrBack();
        VL_DO_DANGLING(pushDeletep(scopeDotp->unlinkFrBack()), scopeDotp);
        nodep->classOrPackageOpp(innerp);
        return true;
    }

    void visit(AstRefDType* nodep) override {

        if (auto* const typeOfp = nodep->typeofp()) {
            iterate(typeOfp);
            // After iteration, typeofp() may have been replaced with a resolved type
            // (e.g., DOT expression like if0.rq_t resolved to REFDTYPE)
            // If it's now a NodeDType, replace this RefDType with it
            if (AstNodeDType* const resolvedDTypep = VN_CAST(nodep->typeofp(), NodeDType)) {
                UINFO(9,
                      indent() << "iface capture typeofp resolved to dtype, replacing RefDType\n");
                resolvedDTypep->unlinkFrBack();
                nodep->replaceWith(resolvedDTypep);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
                // Originally (PR #6637) this block re-captured a resolved
                // RefDType into the iface-capture ledger when user2p held a
                // Cell, to ensure re-resolution during the paramed pass.
                // In practice, the typeofp-resolved RefDType never carries a
                // Cell in user2p: the capture happens earlier when the
                // typedef is first linked.
                if (V3LinkDotIfaceCapture::enabled()) {
                    if (AstRefDType* const resolvedRefp = VN_CAST(resolvedDTypep, RefDType)) {
                        if (VL_UNCOVERABLE(
                                VN_IS(resolvedRefp->user2p(), Cell))) {  // LCOV_EXCL_LINE
                            resolvedRefp->v3fatalSrc(  // LCOV_EXCL_LINE
                                "typeofp resolved RefDType has Cell in user2p;"
                                " expected to be captured already");
                        }
                    }
                }
            }
            return;
        }

        // Resolve its reference
        if (m_statep->forParamed() && nodep->user3()) {
            if (V3LinkDotIfaceCapture::enabled() && nodep->user2p()) {
                UINFO(9, indent() << "iface capture clear user3 for captured typedef name="
                                  << nodep->name() << " cell=" << nodep->user2p());
            }
            nodep->user3(false);
        }
        if (nodep->user3SetOnce()) {
            if (V3LinkDotIfaceCapture::enabled() && nodep->user2p()) {
                UINFO(9, indent() << "iface capture skip revisit name=" << nodep->name()
                                  << " already user3 and captured cell=" << nodep->user2p());
            }
            // Originally this block re-resolved a
            // classOrPackageRef during the paramed pass for RefDTypes that
            // were already visited (user3).  The intent was to ensure
            // T::member references through type parameters stayed linked
            // after deparameterization.  In practice, RefDTypes that reach
            // user3-revisit never carry a classOrPackageOpp in the paramed
            // pass: the class/package is resolved in the primary pass and
            // the skip pointer persists.
            if (VL_UNCOVERABLE(m_statep->forParamed() && nodep->classOrPackageOpp())) {
                nodep->v3fatalSrc(  // LCOV_EXCL_LINE
                    "RefDType user3 revisit with classOrPackageOpp in paramed pass");
            }
            return;
        }
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        if (nodep->classOrPackageOpp()) {
            // Resolve a chained scope (`pkg::cls::t`, `pkg::cls#(P)::t`) from outside in.
            // Stop before using the operand if resolution is deferred or an error is reported.
            if (AstDot* const scopeDotp = VN_CAST(nodep->classOrPackageOpp(), Dot)) {
                if (!reduceScopeDot(nodep, scopeDotp)) return;
            }
            // Re-read: reduceScopeDot may have replaced the operand
            AstNode* const cpackagep = nodep->classOrPackageOpp();
            UASSERT_OBJ(!VN_IS(cpackagep, Dot), cpackagep,
                        "Package/class scope operand should be reduced by now");
            if (AstClassOrPackageRef* const cpackagerefp = VN_CAST(cpackagep, ClassOrPackageRef)) {
                if (m_statep->forParamed() && nodep->paramsp()) {
                    AstNodeModule* const scopep = cpackagerefp->classOrPackageSkipp();
                    // A typedef or type parameter given parameter values is reported below
                    const VSymEnt* const memberp
                        = scopep ? m_statep->getNodeSym(scopep)->findIdFlatNoRef(nodep->name())
                                 : nullptr;
                    if (scopep && scopep->hasParameterList()
                        && (!memberp || VN_IS(memberp->nodep(), Class))) {
                        nodep->v3warn(E_UNSUPPORTED,
                                      "Unsupported: Deferred qualified type reference "
                                      "during parameter specialization : "
                                          << nodep->prettyNameQ());
                        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                        return;
                    }
                }
                {
                    VL_RESTORER_COPY(m_ds);
                    iterate(cpackagerefp);
                    // Keep the qualifier for access checking after specialization.
                    if (m_ds.m_unresolvedClass) return;
                }
                const AstClass* const clsp = VN_CAST(cpackagerefp->classOrPackageNodep(), Class);
                if (clsp && clsp->hasGParam()) {
                    // Unable to link before the instantiation of parameter classes.
                    // The class reference node still has to be visited now to later link
                    // parameters.
                    iterate(cpackagep);
                    return;
                }
                // Defer non-typedef references through typedef aliases of parameterized classes.
                if (m_statep->forPrimary() && !VN_IS(nodep->backp(), Typedef)
                    && isParamedClassRef(cpackagerefp)) {
                    iterate(cpackagep);
                    return;
                }

                // In a typedef, a reference through a type parameter or a parameterized class is
                // resolved once V3Param gives its class, not through the default
                const bool doDefaultTypedef = !(m_resolvingTypedef && m_statep->forPrimary()
                                                && isParamedClassRef(cpackagerefp));
                if (!cpackagerefp->classOrPackageSkipp(doDefaultTypedef)
                    && !cpackagerefp->classOrPackageNodep()) {
                    VSymEnt* const foundp = m_statep->resolveClassOrPackage(
                        m_ds.m_dotSymp, cpackagerefp, true, false, "class/package reference");
                    if (!foundp) return;
                }
                nodep->classOrPackagep(cpackagerefp->classOrPackageSkipp(doDefaultTypedef));
                if (!VN_IS(nodep->classOrPackagep(), Class)
                    && !VN_IS(nodep->classOrPackagep(), Package)) {
                    if (m_statep->forPrimary()) {
                        // It may be a type that comes from parameter class that is not
                        // instantioned yet
                        iterate(cpackagep);
                        return;
                    }
                    // Likely impossible, as error thrown earlier
                    cpackagerefp->v3error(  // LCOV_EXCL_LINE
                        "'::' expected to reference a class/package but referenced "
                        << (nodep->classOrPackagep() ? nodep->classOrPackagep()->prettyTypeNameQ()
                                                     : "'<unresolved-object>'")
                        << "\n"
                        << cpackagerefp->warnMore() + "... Suggest '.' instead of '::'");
                }
            }
            VL_DO_DANGLING(pushDeletep(cpackagep->unlinkFrBack()), cpackagep);
        }

        if (m_ds.m_dotp && (m_ds.m_dotPos == DP_PACKAGE || m_ds.m_dotPos == DP_SCOPE)) {
            UASSERT_OBJ(VN_IS(m_ds.m_dotp->lhsp(), ClassOrPackageRef), m_ds.m_dotp->lhsp(),
                        "Bad package link");
            auto* const cpackagerefp = VN_CAST(m_ds.m_dotp->lhsp(), ClassOrPackageRef);
            UASSERT_OBJ(cpackagerefp->classOrPackageSkipp(), m_ds.m_dotp->lhsp(),
                        "Bad package link");
            nodep->classOrPackagep(cpackagerefp->classOrPackageSkipp());
            m_ds.m_dotPos = DP_SCOPE;
        } else {
            // Allow REFDTYPE under DOT when referencing interface typedefs
            // This is needed for patterns like: typedef iface.a_t a_t;
            // The dependency graph handles resolution when IfaceCapture is disabled
            const bool ifaceFinalSegmentAllowed
                = (m_ds.m_dotPos == DP_FINAL) && m_ds.m_dotSymp
                  && VN_IS(m_ds.m_dotSymp->nodep(), Cell)
                  && VN_CAST(m_ds.m_dotSymp->nodep(), Cell)->modp()
                  && VN_IS(VN_CAST(m_ds.m_dotSymp->nodep(), Cell)->modp(), Iface);
            if (!ifaceFinalSegmentAllowed) {
                checkNoDot(nodep);
            } else {
                UINFO(9, indent() << "allow REFDTYPE under DOT for iface typedef name="
                                  << nodep->prettyNameQ() << " dotSym=" << m_ds.m_dotSymp);
                // Clear the dot state so we don't propagate errors
                m_ds.m_dotPos = DP_SCOPE;
            }
        }
        if (!nodep->typedefp() && !nodep->subDTypep()) {
            const VSymEnt* foundp;
            if (nodep->classOrPackagep()) {
                foundp = m_statep->getNodeSym(nodep->classOrPackagep())
                             ->findIdFlatNoRef(nodep->name());
            } else if (m_ds.m_dotPos == DP_FIRST || m_ds.m_dotPos == DP_NONE) {
                foundp = findDeclaredBefore(
                    findIdFallbackSkipMemberDType(m_curSymp, nodep->name()), nodep->name());
                if (foundp) checkWildcardImportRef(nodep, foundp);
            } else {
                // Defensive: dotPos should be DP_FIRST/DP_NONE or classOrPackagep set.
                v3fatalSrc("Unexpected dotPos="
                           << static_cast<int>(m_ds.m_dotPos)  // LCOV_EXCL_LINE
                           << " in RefDType lookup for "
                           << nodep->prettyNameQ());  // LCOV_EXCL_LINE
                foundp = nullptr;  // LCOV_EXCL_LINE
            }
            {
                if (AstTypedef* const defp
                    = foundp ? VN_CAST(foundp->nodep(), Typedef) : nullptr) {
                    // Don't check if typedef is to a <type T>::<reference> as might not be
                    // resolved yet
                    if (!nodep->classOrPackagep() && !defp->isUnderClass())
                        checkDeclOrder(nodep, defp);
                    nodep->typedefp(defp);
                    nodep->classOrPackagep(foundp->classOrPackagep());

                } else if (AstParamTypeDType* const defp
                           = foundp ? VN_CAST(foundp->nodep(), ParamTypeDType) : nullptr) {
                    // A PARAMTYPEDTYPE's child REFDTYPE referencing itself is the normal
                    // AST structure for type parameters (e.g., "type T = base" has a child
                    // REFDTYPE for the default type). Only error on true recursion where
                    // a TYPEDEF contains a reference back to itself.
                    const bool isParamTypeChild = (defp == nodep->backp());
                    const bool isTypedefRecursion
                        = isParamTypeChild && VN_IS(defp->backp(), Typedef);
                    if (isTypedefRecursion) {
                        nodep->v3error("Reference to '"
                                       << m_ds.m_dotText << (m_ds.m_dotText == "" ? "" : ".")
                                       << nodep->prettyName() << "'"
                                       << " type would form a recursive definition");
                        nodep->refDTypep(nodep->findVoidDType());  // Try to reduce later errors
                    } else {
                        nodep->refDTypep(defp);
                        nodep->classOrPackagep(foundp->classOrPackagep());
                        captureIfaceParamType(nodep, defp);
                    }
                } else if (AstClass* const defp
                           = foundp ? VN_CAST(foundp->nodep(), Class) : nullptr) {
                    // Don't check if typedef is to a <type T>::<reference> as might not be
                    // resolved yet
                    if (!nodep->classOrPackagep()) checkDeclOrder(nodep, defp);
                    AstPin* const paramsp = nodep->paramsp();
                    if (paramsp) paramsp->unlinkFrBackWithNext();
                    AstClassRefDType* const newp
                        = new AstClassRefDType{nodep->fileline(), defp, paramsp};
                    newp->classOrPackagep(foundp->classOrPackagep());
                    nodep->replaceWith(newp);
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    return;
                } else if (m_insideClassExtParam) {
                    return;
                } else {
                    if (foundp) {
                        UINFO(1, "Found sym node: " << foundp->nodep());
                        nodep->v3error("Expecting a data type: "
                                       << nodep->prettyNameQ()
                                       << ", found: " << foundp->nodep()->prettyTypeNameQ());
                    } else {
                        nodep->v3error("Can't find typedef/interface: " << nodep->prettyNameQ());
                    }
                    // Prevent errors on the parameters of the unresolved type
                    if (nodep->paramsp()) pushDeletep(nodep->paramsp()->unlinkFrBackWithNext());
                }
            }
        }
        if (AstPin* const paramsp = nodep->paramsp()) {
            // Only a class reference takes parameter values, and it was replaced above
            nodep->v3error("Parameter values applied to "
                           << nodep->prettyNameQ()
                           << ", which is not a parameterized class (IEEE 1800-2023 A.2.2.1)");
            pushDeletep(paramsp->unlinkFrBackWithNext());
        }
        iterateChildren(nodep);
    }
    void visit(AstRequireDType* nodep) override {
        // Handle type validation for localparam type assignments
        // Iterate child to resolve any ParseRef nodes
        iterateChildren(nodep);
        // Only emit error if the child is not a type.
        // Do NOT unwrap valid types here - leave that to V3Width.
        // Unwrapping here breaks type parameter resolution during cloning.
        // Allow Dot through to defer the handling until the dot expression is resolved.
        if (nodep->lhsp() && !VN_IS(nodep->lhsp(), NodeDType) && !VN_IS(nodep->lhsp(), Dot)) {
            // Not a type - emit error
            if (VN_IS(nodep->lhsp(), Const)) {
                nodep->lhsp()->v3error("Expecting a data type, not a constant");
            } else {
                nodep->lhsp()->v3error("Expecting a data type, not "
                                       << nodep->lhsp()->typeName() << ": '"
                                       << nodep->lhsp()->prettyName() << "'");
            }
            // Replace with void to keep AST valid and allow clean exit
            nodep->replaceWith(new AstVoidDType{nodep->fileline()});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
    }
    void visit(AstDpiExport* nodep) override {
        // AstDpiExport: Make sure the function referenced exists, then dump it
        LINKDOT_VISIT_START();
        iterateChildren(nodep);
        checkNoDot(nodep);
        VSymEnt* const foundp = m_curSymp->findIdFallback(nodep->name());
        AstNodeFTask* const taskp = foundp ? VN_AS(foundp->nodep(), NodeFTask) : nullptr;
        if (!taskp) {
            nodep->v3error(
                "Can't find definition of exported task/function: " << nodep->prettyNameQ());
        } else if (foundp->imported() || !m_curSymp->findIdFlat(nodep->name())) {
            nodep->v3error("DPI export must be declared in the scope that defines the "
                           "exported task/function (IEEE 1800-2023 35.7): "
                           << nodep->prettyNameQ() << '\n'
                           << nodep->warnContextPrimary() << '\n'
                           << taskp->warnOther() << "... Location of definition\n"
                           << taskp->warnContextSecondary());
        } else if (taskp->dpiExport()) {
            nodep->v3error("Function was already DPI Exported, duplicate not allowed: "
                           << nodep->prettyNameQ());
        } else {
            taskp->dpiExport(true);
            if (nodep->cname() != "") taskp->cname(nodep->cname());
        }
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    // The instance, or top module, holding the scope an upward name starts with, if that scope
    // is not itself an instance or a module, nor in a package or class
    static const VSymEnt* upwardScopeInstance(const VSymEnt* firstSymp) {
        const VSymEnt* symp = firstSymp;
        while (symp && !VN_IS(symp->nodep(), Cell) && !VN_IS(symp->nodep(), NodeModule)) {
            symp = symp->parentp();
        }
        // Only a top module has a module symbol of its own; packages and classes do not count
        if (symp == firstSymp || !symp) return nullptr;
        return VN_IS(symp->nodep(), Cell) || VN_IS(symp->nodep(), Module) ? symp : nullptr;
    }
    // True if an instance of the current module resolves the first identifier of a name to
    // another node than firstSymp's (an imported name has a symbol of its own in each importer)
    bool assertControlFirstVaries(FileLine* fl, const string& firstName,
                                  const VSymEnt* firstSymp) {
        for (VSymEnt* const cellSymp : m_statep->moduleInstanceSyms(m_modp)) {
            string baddot;
            VSymEnt* okSymp = nullptr;
            const VSymEnt* const symp
                = m_statep->findAssertCtlDotted(fl, cellSymp, firstName, baddot, okSymp, true);
            if (!symp || symp->nodep() != firstSymp->nodep()) return true;
        }
        return false;
    }
    // True if a dotted name, found from lookupSymp as foundp, continues past a class type: a
    // class member is named with '::', not '.' (IEEE 1800-2023 8.23, 23.7.1)
    bool assertControlThroughClass(FileLine* fl, VSymEnt* lookupSymp, const string& path,
                                   const VSymEnt* foundp) {
        const string firstName = path.substr(0, path.find('.'));
        if (firstName == path) return false;
        string baddot;
        VSymEnt* okSymp = nullptr;
        const VSymEnt* const firstSymp
            = firstName == "$root"
                  ? nullptr
                  : m_statep->findAssertCtlDotted(fl, lookupSymp, firstName, baddot, okSymp, true);
        for (const VSymEnt* symp = foundp->parentp(); symp; symp = symp->parentp()) {
            if (VN_IS(symp->nodep(), Class)) return true;
            if (symp == firstSymp) break;
        }
        return false;
    }
    static bool isAssertControlTarget(const AstNode* nodep) {
        return VN_IS(nodep, Cell) || VN_IS(nodep, NodeBlock) || VN_IS(nodep, GenBlock)
               || VN_IS(nodep, NodeFTask) || VN_IS(nodep, Module);
    }
    // The scope whose statements hold the assertions under an assertion control target
    static const AstNode* assertControlTargetBody(const AstNode* nodep) {
        if (const AstCell* const cellp = VN_CAST(nodep, Cell)) return cellp->modp();
        return nodep;
    }
    struct AssertCtlReach final {
        AstNode* targetp = nullptr;
        string instancePath;
        string childPath;
        std::vector<const VSymEnt*> callers{};  // Concrete callers reaching this route
        bool concreteIface = false;  // Proven interface occurrence, not a type representative
    };
    using AssertCtlReachKeys
        = std::unordered_map<const AstNode*, std::unordered_map<string, size_t>>;
    static void addAssertCtlReach(std::vector<AssertCtlReach>& reaches, AssertCtlReachKeys& seen,
                                  AssertCtlReach reach, const VSymEnt* callerp) {
        // Preserve first encounter order while recording which callers use each route.
        const auto entry = seen[assertControlTargetBody(reach.targetp)].emplace(
            reach.instancePath + '\0' + reach.childPath, reaches.size());
        if (entry.second) reaches.push_back(std::move(reach));
        reaches[entry.first->second].callers.push_back(callerp);
    }
    static void assertCtlBadReach(AstNodeExpr* itemp, const VSymEnt* callerp, const string& path) {
        itemp->v3error("Assertion control target is not a scope or assertion from '"
                       << AstNode::prettyName(assertionScopePath(callerp)) << "': '"
                       << AstNode::prettyName(path) << "' (IEEE 1800-2023 20.11).");
    }
    bool assertControlPlainReach(AstNodeExpr* itemp, VSymEnt* callerp, const string& path,
                                 const string& firstName, bool absolute, AssertCtlReach& reach,
                                 const VSymEnt** resolvedpp = nullptr) {
        FileLine* const flp = itemp->fileline();
        string baddot;
        VSymEnt* okSymp = nullptr;
        const VSymEnt* const foundp
            = m_statep->findAssertCtlDotted(flp, callerp, path, baddot, okSymp, true);
        AstNode* const targetp = foundp ? foundp->nodep() : nullptr;
        if (!isAssertControlTarget(targetp)
            || assertControlThroughClass(flp, callerp, path, foundp)) {
            assertCtlBadReach(itemp, callerp, path);
            return false;
        }
        const VSymEnt* instancep = foundp;
        while (instancep && !VN_IS(instancep->nodep(), Cell)
               && !VN_IS(instancep->nodep(), Module)) {
            instancep = instancep->parentp();
        }
        if (!instancep) {
            assertCtlBadReach(itemp, callerp, path);
            return false;
        }
        if (resolvedpp) *resolvedpp = foundp;
        if (absolute) {
            reach = {targetp, assertionScopePath(instancep), assertionScopePath(foundp)};
            return true;
        }
        const VSymEnt* const firstp
            = m_statep->findAssertCtlDotted(flp, callerp, firstName, baddot, okSymp, true);
        UASSERT_OBJ(firstp, itemp, "Upward assertion control scope without its first scope");
        string instancePath;
        string childPath;
        string holdingPath;
        if ((!assertionRelativeScopePath(instancep, firstp, instancePath)
             && !assertionRelativeScopePath(firstp, instancep, holdingPath))
            || !assertionRelativeScopePath(foundp, firstp, childPath)) {
            assertCtlBadReach(itemp, callerp, path);
            return false;
        }
        reach = {targetp, VString::dot(firstName, ".", instancePath),
                 VString::dot(firstName, ".", childPath)};
        return true;
    }
    static AstAssertCtlTargetSet*
    flushAssertCtlTargets(AstAssertCtlArgs* argsp,
                          std::unordered_map<string, AstAssertCtlTarget*>& targets) {
        if (!argsp->targetsp()) return nullptr;
        AstAssertCtlTargetSet* const setp = new AstAssertCtlTargetSet{
            argsp->fileline(), argsp->targetsp()->unlinkFrBackWithNext()};
        targets.clear();
        argsp->addSetsp(setp);
        return setp;
    }
    void addAssertCtlTargets(const std::vector<AssertCtlReach>& reaches, AstAssertCtlArgs* argsp,
                             std::unordered_map<string, AstAssertCtlTarget*>& targets,
                             bool absolute = false) {
        const bool sparse = reaches.size() > 1;
        if (sparse) flushAssertCtlTargets(argsp, targets);
        for (const AssertCtlReach& reach : reaches) {
            AssertControlTargetVisitor{m_statep->assertCtlSites(),
                                       reach.targetp,
                                       argsp,
                                       reach.instancePath,
                                       reach.childPath,
                                       targets,
                                       sparse && !reach.concreteIface,
                                       absolute || reach.concreteIface};
            if (!sparse) continue;
            AstAssertCtlTargetSet* setp = flushAssertCtlTargets(argsp, targets);
            if (!setp) {
                // An empty route still identifies its callers for concrete scoping.
                setp = new AstAssertCtlTargetSet{argsp->fileline(), nullptr};
                argsp->addSetsp(setp);
            }
            std::unordered_set<const AstAssertCtlCaller*> seen;
            for (const VSymEnt* const symp : reach.callers) {
                AstAssertCtlCaller* const callerp = m_statep->assertCtlSites().callerp(symp);
                UASSERT_OBJ(callerp, argsp, "No concrete caller for assertion selector");
                if (seen.emplace(callerp).second) {
                    setp->addCallersp(new AstAssertCtlCallerRef{argsp->fileline(), callerp});
                }
            }
        }
    }
    // Upward names can reach different elaborated bodies. The scoped pass binds
    // each instance only to the declarations its path actually reaches (IEEE 23.8).
    void assertControlUpward(AstNodeExpr* itemp, AstAssertCtlArgs* argsp, const string& path,
                             const string& firstName,
                             std::unordered_map<string, AstAssertCtlTarget*>& targets) {
        const std::vector<VSymEnt*>& instanceSyms = m_statep->moduleInstanceSyms(m_modp);
        UASSERT_OBJ(!instanceSyms.empty(), itemp, "Module resolving names has no instance");
        std::vector<AssertCtlReach> reaches;
        AssertCtlReachKeys seen;
        const VSymEnt* commonTargetp = nullptr;
        bool common = instanceSyms.size() > 1 && !VN_IS(m_modp, Class);
        for (VSymEnt* const callerp : instanceSyms) {
            AssertCtlReach reach;
            const VSymEnt* resolvedp = nullptr;
            if (!assertControlPlainReach(itemp, assertControlCallerScope(callerp), path, firstName,
                                         false, reach, &resolvedp)) {
                return;
            }
            if (!commonTargetp) commonTargetp = resolvedp;
            common &= commonTargetp == resolvedp;
            addAssertCtlReach(reaches, seen, std::move(reach), callerp);
        }
        // The same resolved symbol, not just the same declaration, proves every caller
        // reached one concrete instance. Point at it directly so the list can be shared.
        for (const VSymEnt* symp = commonTargetp; common && symp; symp = symp->parentp()) {
            const AstCell* const cellp = VN_CAST(symp->nodep(), Cell);
            if (cellp && cellp->assertCtlIfaceOriginp()) common = false;
        }
        if (common) {
            AssertCtlReach absolute;
            VSymEnt* const callerp = assertControlCallerScope(instanceSyms.front());
            if (assertControlPlainReach(itemp, callerp, path, firstName, true, absolute)) {
                addAssertCtlTargets({std::move(absolute)}, argsp, targets, true);
            }
        } else {
            addAssertCtlTargets(reaches, argsp, targets);
        }
    }
    // The last port of interface type in a scope name, as found from one instance's symbols
    struct AssertCtlPortCrossing final {
        size_t components = 0;  // Written components up to and including that port, or 0
        VSymEnt* anchorp = nullptr;  // Interface instance the symbols reach through it
        const VSymEnt* foundp = nullptr;  // The whole name, resolved below the anchor
        const AstCell* boundaryp = nullptr;  // Opaque hierarchical instance on the path
        bool modport = false;  // That port selects a modport
        bool isVirtual = false;  // A component is a virtual interface variable
    };
    // Resolve a scope name component by component. Past a port of interface type, the rest of
    // the name is resolved within the interface instance the symbols reach through that port.
    AssertCtlPortCrossing assertControlPortCrossing(FileLine* flp, VSymEnt* lookupSymp,
                                                    const std::vector<string>& names,
                                                    const size_t start = 0) {
        AssertCtlPortCrossing crossing;
        VSymEnt* basep = lookupSymp;
        bool allowUpward = start == 0;
        string rest;
        for (size_t i = start; i < names.size(); ++i) {
            rest = VString::dot(rest, ".", names[i]);
            string baddot;
            VSymEnt* okSymp = nullptr;
            // Past a port, only names within the interface instance (or modport) reached
            const VSymEnt* const symp = m_statep->findAssertCtlDotted(
                flp, basep, rest, baddot, okSymp, allowUpward, &crossing.boundaryp);
            if (!symp) {
                // Virtual interface arrays have no elaborated element symbols. Probe their
                // declaration only for the diagnostic, not for target resolution.
                string declaration = rest;
                while (VString::endsWith(declaration, "__KET__")) {
                    const size_t bra = declaration.rfind("__BRA__");
                    if (bra == string::npos || declaration.find('.', bra) != string::npos) break;
                    declaration.resize(bra);
                }
                if (!crossing.boundaryp && declaration != rest) {
                    const VSymEnt* const arrayp = m_statep->findAssertCtlDotted(
                        flp, basep, declaration, baddot, okSymp, allowUpward);
                    AstVar* const varp = arrayp ? VN_CAST(arrayp->nodep(), Var) : nullptr;
                    AstNodeDType* const dtypep = varp ? varp->subDTypep() : nullptr;
                    if (VN_IS(dtypep, UnpackArrayDType) || VN_IS(dtypep, BracketArrayDType)) {
                        const AstIfaceRefDType* const ifp
                            = LinkDotState::ifaceRefFromArray(dtypep);
                        crossing.isVirtual = ifp && ifp->isVirtual();
                    }
                }
                break;
            }
            if (i + 1 == names.size()) crossing.foundp = symp;
            const AstVar* const varp = VN_CAST(symp->nodep(), Var);
            if (!varp) continue;
            AstIfaceRefDType* const ifacerefp = LinkDotState::ifaceRefFromArray(varp->subDTypep());
            if (!ifacerefp) continue;
            // A concrete suffix must not cross another interface variable via its type.
            if (start != 0) {
                crossing.components = i + 1;
                return crossing;
            }
            if (ifacerefp->isVirtual()) {
                crossing.isVirtual = true;
                continue;
            }
            AstIface* const ifacep = ifacerefp->ifaceViaCellp();
            if (!ifacep || !LinkDotState::existsNodeSym(ifacep)) continue;
            // Only through an instance of the interface, not a top-level interface module
            if (!VN_IS(LinkDotState::getNodeSym(ifacep)->nodep(), Cell)) continue;
            crossing.components = i + 1;
            crossing.anchorp = LinkDotState::getNodeSym(ifacep);
            crossing.modport = ifacerefp->isModport();
            crossing.foundp = nullptr;
            // Through a modport, only the names it lists are found, as for other references
            basep = crossing.anchorp;
            if (crossing.modport) {
                VSymEnt* const modportSymp
                    = crossing.anchorp->findIdFlat(ifacerefp->modportName());
                if (!modportSymp || !VN_IS(modportSymp->nodep(), Modport)) break;
                // A name the modport does not list, such as an assertion label, is not reached
                const bool unlisted
                    = i + 1 < names.size() && !modportSymp->findIdFlat(names[i + 1]);
                if (ifacerefp->connModport()) {
                    // Other simulators reach the names of the interface through a modport only
                    // the instance connection names
                    if (unlisted) {
                        flp->v3warn(NONSTD, "Non-standard assertion control scope "
                                                << AstNode::prettyNameQ(names[i + 1])
                                                << " through modport "
                                                << AstNode::prettyNameQ(ifacerefp->modportName())
                                                << ", named by the connection, which does not "
                                                   "list it");
                    }
                    crossing.modport = false;
                } else {
                    if (unlisted) break;
                    basep = modportSymp;
                }
            }
            allowUpward = false;
            rest.clear();
        }
        return crossing;
    }
    // The scope of this statement within one instance of its module: the instance's copies of
    // the blocks and subroutines holding it
    VSymEnt* assertControlCallerScope(VSymEnt* callerSymp) {
        if (callerSymp == m_modSymp) return m_curSymp;
        std::vector<const VSymEnt*> chain;
        for (const VSymEnt* symp = m_curSymp; symp != m_modSymp; symp = symp->parentp()) {
            UASSERT_OBJ(symp, m_modp, "Assertion control statement scope outside its module");
            chain.push_back(symp);
        }
        VSymEnt* scopep = callerSymp;
        std::reverse(chain.begin(), chain.end());
        for (const VSymEnt* const declp : chain) {
            // Generated block names can differ between instances; use declaration identity.
            const auto parents = m_assertCtlChildren.try_emplace(scopep);
            auto& children = parents.first->second;
            if (parents.second) {
                for (const auto& entry : scopep->idNameMap()) {
                    children.emplace(entry.second->nodep(), entry.second);
                }
            }
            const auto child = children.find(declp->nodep());
            UASSERT_OBJ(child != children.end(), m_modp,
                        "Module instance without an assertion control scope");
            scopep = child->second;
        }
        return scopep;
    }
    bool assertControlPortReach(AstNodeExpr* itemp, const VSymEnt* callerp, const string& path,
                                const std::vector<string>& names,
                                const AssertCtlPortCrossing& crossing, AssertCtlReach& reach,
                                bool absolute = false) {
        const VSymEnt* const foundp = crossing.foundp;
        const bool portTarget = crossing.components == names.size();
        AstNode* const targetp = portTarget ? crossing.anchorp->nodep()
                                 : foundp   ? foundp->nodep()
                                            : nullptr;
        if (!isAssertControlTarget(targetp)) {
            assertCtlBadReach(itemp, callerp, path);
            return false;
        }
        if (crossing.modport) {
            // A modport lists the names reachable through the port, which cannot include
            // assertion control state
            itemp->v3warn(E_UNSUPPORTED,
                          "Unsupported: assertion control scope through a modport port: '"
                              << AstNode::prettyName(path) << "'");
            return false;
        }
        // The target must be within the interface instance reached through the port, and not
        // through a class type (IEEE 1800-2023 8.23): a name imported into the interface is
        // not visible by a hierarchical reference into it (IEEE 1800-2023 26.3)
        const VSymEnt* const targetSymp = portTarget ? crossing.anchorp : foundp;
        const VSymEnt* instanceSymp = nullptr;
        bool withinAnchor = false;
        for (const VSymEnt* symp = targetSymp; symp; symp = symp->parentp()) {
            if (VN_IS(symp->nodep(), Class)) break;
            if (!instanceSymp && VN_IS(symp->nodep(), Cell)) instanceSymp = symp;
            if (symp == crossing.anchorp) {
                withinAnchor = true;
                break;
            }
        }
        string instanceRest;
        string childRest;
        if (!withinAnchor || !instanceSymp
            || !assertionRelativeScopePath(instanceSymp, crossing.anchorp, instanceRest)
            || !assertionRelativeScopePath(targetSymp, crossing.anchorp, childRest)) {
            assertCtlBadReach(itemp, callerp, path);
            return false;
        }
        if (absolute) {
            reach = {targetp, assertionScopePath(instanceSymp), assertionScopePath(targetSymp)};
            return true;
        }
        string prefix;
        for (size_t i = names.front() == "$root" ? 1 : 0; i < crossing.components; ++i) {
            prefix = VString::dot(prefix, ".", names[i]);
        }
        reach = {targetp, VString::dot(prefix, ".", instanceRest),
                 VString::dot(prefix, ".", childRest)};
        return true;
    }
    static const AstIfaceRefDType* assertCtlStaticIfaceType(const AstVar* varp) {
        if (!varp->isIfaceRef()) return nullptr;
        AstNodeDType* const subp = varp->subDTypep();
        AstIfaceRefDType* const dtypep
            = VN_CAST(subp ? subp->skipRefOrNullp() : nullptr, IfaceRefDType);
        return dtypep && !dtypep->isVirtual() && !dtypep->isModport() ? dtypep : nullptr;
    }
    // Follow the pin from a concrete formal to either another formal or the interface cell.
    VSymEnt* assertCtlIfacePin(const VSymEnt* portp) {
        const AstVar* const varp = VN_AS(portp->nodep(), Var);
        if (!assertCtlStaticIfaceType(varp) || varp->isIfaceParent() || portp->imported()) {
            return nullptr;
        }
        const VSymEnt* const parentp = portp->parentp();
        const AstCell* const callerp = parentp ? VN_CAST(parentp->nodep(), Cell) : nullptr;
        if (!callerp || !parentp->parentp() || callerp->assertCtlIfaceOriginp()
            || (v3Global.opt.hierarchical() && callerp->modp()->hierBlock())) {
            return nullptr;
        }
        const auto pins = m_assertCtlPins.try_emplace(callerp);
        auto& byVar = pins.first->second;
        if (pins.second) {
            for (const AstPin* const pinp : callerp->pinspList()) {
                if (!pinp->modVarp()) continue;
                const auto entry = byVar.emplace(pinp->modVarp(), pinp);
                if (!entry.second) entry.first->second = nullptr;
            }
        }
        const auto pin = byVar.find(varp);
        if (pin == byVar.end() || !pin->second || pin->second->explicitModport()) return nullptr;
        const AstVarRef* const refp = VN_CAST(pin->second->exprp(), VarRef);
        const AstVar* const actualp = refp ? refp->varp() : nullptr;
        if (!actualp) return nullptr;

        // A plain pin reference is lexical to the instantiator. Re-find its declaration
        // in that instance, without following interface aliases or crossing a cell boundary.
        const string name = actualp->name();
        for (VSymEnt* scopep = parentp->parentp(); scopep; scopep = scopep->parentp()) {
            if (VSymEnt* const symp = scopep->findIdFlatNoRef(name)) {
                if (symp->nodep() != actualp || symp->parentp() != scopep || symp->imported()) {
                    return nullptr;
                }
                if (!actualp->isIfaceParent()) return symp;
                const AstIfaceRefDType* const dtypep = assertCtlStaticIfaceType(actualp);
                const AstCell* const cellp = dtypep ? dtypep->cellp() : nullptr;
                if (!cellp || cellp->assertCtlIfaceOriginp() || !VN_IS(cellp->modp(), Iface)) {
                    return nullptr;
                }
                VSymEnt* const concretep = scopep->findIdFlatNoRef(cellp->origName());
                return concretep && concretep->nodep() == cellp && concretep->parentp() == scopep
                           ? concretep
                           : nullptr;
            }
            if (VN_IS(scopep->nodep(), Cell) || VN_IS(scopep->nodep(), NodeModule)) break;
        }
        return nullptr;
    }
    // Memoize both outcomes along the chain: several concrete callers can forward one formal.
    VSymEnt* assertCtlStaticIface(FileLine* flp, VSymEnt* scopep, const string& name) {
        string baddot;
        VSymEnt* okp = nullptr;
        VSymEnt* symp = m_statep->findAssertCtlDotted(flp, scopep, name, baddot, okp, true);
        if (!symp || !VN_IS(symp->nodep(), Var)) return nullptr;
        std::vector<const VSymEnt*> formals;
        while (symp && VN_IS(symp->nodep(), Var)) {
            const auto cached = m_assertCtlStaticIfaces.try_emplace(symp, nullptr);
            if (!cached.second) {
                symp = cached.first->second;
                break;
            }
            formals.push_back(symp);
            symp = assertCtlIfacePin(symp);
        }
        for (const VSymEnt* const formalp : formals) {
            m_assertCtlStaticIfaces.find(formalp)->second = symp;
        }
        return symp;
    }
    // A scope name through a port of interface type names the instance connected to the port
    // (IEEE 1800-2023 20.11, 25.3). The symbols here reach one representative instance of the
    // interface instead, so the name is kept as written up to the last such port, and the
    // scoped pass binds it through each instance's actual connection, as it does other
    // references through ports. The remainder below that port is the same in every instance of
    // the interface body reached. The name is resolved from the statement's scope in every
    // instance of the module holding it: instances connected to differently elaborated bodies
    // (other parameters or interface types) add each body's sites as optional references, as
    // for upward names. Returns whether the name crosses such a port, and so was handled here.
    bool assertControlThroughPort(AstNodeExpr* itemp, AstAssertCtlArgs* argsp, const string& path,
                                  std::unordered_map<string, AstAssertCtlTarget*>& targets) {
        FileLine* const flp = itemp->fileline();
        std::vector<string> names;
        for (const string& name : VString::split(path, '.')) names.push_back(name);
        std::vector<VSymEnt*> scopes;
        const std::vector<VSymEnt*>& callerSyms = m_statep->moduleInstanceSyms(m_modp);
        for (VSymEnt* const callerSymp : callerSyms) {
            scopes.push_back(assertControlCallerScope(callerSymp));
        }
        // Package code, which has no instances, and cannot name a port
        if (scopes.empty()) scopes.push_back(m_curSymp);
        std::vector<AssertCtlPortCrossing> crossings;
        size_t crossingCount = 0;
        for (VSymEnt* const scopep : scopes) {
            crossings.push_back(assertControlPortCrossing(flp, scopep, names));
            const AssertCtlPortCrossing& crossing = crossings.back();
            if (const AstCell* const boundaryp = crossing.boundaryp) {
                warnAssertControlHierarchy(itemp, boundaryp, path);
                return true;
            }
            if (crossing.isVirtual) {
                itemp->v3warn(E_UNSUPPORTED,
                              "Unsupported: assertion control scope through a virtual interface: '"
                                  << AstNode::prettyName(path) << "'");
                return true;
            }
            // A name a modport does not list keeps the existing diagnostic
            if (crossing.components
                && !(crossing.modport && crossing.components < names.size() && !crossing.foundp)) {
                ++crossingCount;
            }
        }
        if (!crossingCount) return false;
        // From $root or a top module, an unproven route is resolved as written from $root.
        // A proven interface route instead uses the actual connected occurrence.
        const bool fromRoot = names[0] == "$root";
        bool absolute = true;
        if (!fromRoot) {
            for (VSymEnt* const scopep : scopes) {
                string baddot;
                VSymEnt* okSymp = nullptr;
                const VSymEnt* const firstSymp
                    = m_statep->findAssertCtlDotted(flp, scopep, names[0], baddot, okSymp, true);
                const AstNodeModule* const firstModp
                    = firstSymp ? VN_CAST(firstSymp->nodep(), NodeModule) : nullptr;
                if (!firstModp || !firstModp->isTop()
                    || firstSymp->parentp() != m_statep->rootEntp()) {
                    absolute = false;
                }
            }
        }
        std::vector<AssertCtlReach> reaches;
        AssertCtlReachKeys seen;
        std::unordered_map<const VSymEnt*, size_t> cohorts;
        constexpr size_t unproven = std::numeric_limits<size_t>::max();
        for (size_t idx = 0; idx < scopes.size(); ++idx) {
            const AssertCtlPortCrossing& crossing = crossings[idx];
            VSymEnt* const scopep = scopes[idx];
            const VSymEnt* const callerp = callerSyms.empty() ? m_modSymp : callerSyms[idx];
            if (scopes.size() > 1 && !VN_IS(m_modp, Class) && crossing.components == 1
                && !crossing.modport) {
                if (VSymEnt* const anchorp = assertCtlStaticIface(flp, scopep, names.front())) {
                    // A cohort is keyed by the verified occurrence, not the cell declaration.
                    const auto cohort = cohorts.try_emplace(anchorp, unproven);
                    if (cohort.second) {
                        AssertCtlPortCrossing concrete
                            = assertControlPortCrossing(flp, anchorp, names, 1);
                        if (concrete.boundaryp) {
                            warnAssertControlHierarchy(itemp, concrete.boundaryp, path);
                            return true;
                        }
                        if (!concrete.components && !concrete.isVirtual) {
                            concrete.components = 1;
                            concrete.anchorp = anchorp;
                            AssertCtlReach reach;
                            if (!assertControlPortReach(itemp, scopep, path, names, concrete,
                                                        reach, true)) {
                                return true;
                            }
                            reach.concreteIface = true;
                            cohort.first->second = reaches.size();
                            reaches.push_back(std::move(reach));
                        }
                    }
                    if (cohort.first->second != unproven) {
                        reaches[cohort.first->second].callers.push_back(callerp);
                        continue;
                    }
                }
            }
            AssertCtlReach reach;
            if (!crossing.components) {
                if (!assertControlPlainReach(itemp, scopep, path, names.front(), absolute,
                                             reach)) {
                    return true;
                }
            } else if (!assertControlPortReach(itemp, scopep, path, names, crossing, reach)) {
                return true;
            }
            addAssertCtlReach(reaches, seen, std::move(reach), callerp);
        }
        addAssertCtlTargets(reaches, argsp, targets, absolute);
        return true;
    }
    // Whether a reference reads a parameter whose value can differ between the instances sharing
    // this module: one found upward, outside this module, or one read through another module
    // instance, which names the declaration of the unelaborated module. A generate-qualified
    // name below this module, and a direct name of an interface instance or port in module
    // code, are relinked to the elaborated instance instead.
    bool assertCtlInstanceParam(const AstVarXRef* refp) {
        if (!refp->varp() || !refp->varp()->isParam()) return false;
        string baddot;
        VSymEnt* okSymp = nullptr;
        const VSymEnt* symp = m_statep->findAssertCtlDotted(refp->fileline(), m_curSymp,
                                                            refp->dotted(), baddot, okSymp, true);
        // A class is elaborated with the module declaring it
        const VSymEnt* ownp = m_curSymp;
        bool inClass = false;
        while (ownp && !VN_IS(ownp->nodep(), Cell)
               && (!VN_IS(ownp->nodep(), NodeModule) || VN_IS(ownp->nodep(), Class))) {
            inClass |= VN_IS(ownp->nodep(), Class);
            ownp = ownp->parentp();
        }
        bool throughModule = false;
        for (; symp && symp != ownp; symp = symp->parentp()) {
            const AstCell* const cellp = VN_CAST(symp->nodep(), Cell);
            if (cellp && !VN_IS(cellp->modp(), Iface)) throughModule = true;
        }
        if (!symp) return true;
        if (refp->containsGenBlock()) return false;
        // Only a direct name in module code is relinked to the elaborated interface instance
        if (refp->varp()->isIfaceParam()
            && (inClass || refp->dotted().find('.') != string::npos)) {
            return true;
        }
        return throughModule;
    }
    string assertControlPath(AstNodeExpr* nodep, bool* nonconstantp = nullptr) {
        if (const AstParseRef* const refp = VN_CAST(nodep, ParseRef)) return refp->name();
        if (const AstDot* const dotp = VN_CAST(nodep, Dot)) {
            const string lhs = assertControlPath(VN_AS(dotp->lhsp(), NodeExpr), nonconstantp);
            const string rhs = assertControlPath(VN_AS(dotp->rhsp(), NodeExpr), nonconstantp);
            return lhs.empty() || rhs.empty() ? "" : VString::dot(lhs, ".", rhs);
        }
        if (AstSelBit* const selp = VN_CAST(nodep, SelBit)) {
            const int errors = V3Error::errorCount();
            symIterateNull(selp->bitp(), m_curSymp);
            if (V3Error::errorCount() != errors) return "";
            if (m_statep->forPrimary()) {
                selp->bitp()->foreach([&](const AstVarXRef* refp) {
                    if (assertCtlInstanceParam(refp)) {
                        refp->v3error("Assertion control scope index reads parameter "
                                      << refp->prettyNameQ()
                                      << " of another instance, which a constant expression "
                                         "cannot (IEEE 1800-2023 A.8.4, 11.2.1).");
                    }
                });
            }
            if (selp->bitp()->exists([](const AstEnumItemRef* refp) {
                    return refp->containsGenBlock() && !refp->dotted().empty();
                })) {
                // Unlike parameter names, enum names in a constant primary do not take
                // a generate hierarchy prefix.
                if (m_statep->forParamed()) {
                    selp->bitp()->v3error(
                        "Generate-qualified enum item in assertion control scope index "
                        "(IEEE 1800-2023 A.8.4, 11.2.1).");
                }
                return "";
            }
            const auto generatedParameter = [](const AstVarXRef* refp) {
                return refp->containsGenBlock() && refp->varp() && refp->varp()->isParam();
            };
            // Type queries depend on the operand's type, not its runtime value.
            if (m_statep->forParamed()
                && selp->bitp()->exists([](const AstAttrOf*) { return true; })) {
                V3Width::widthParamsEdit(selp->bitp());
            }
            // Check before folding can erase a runtime value or an unsupported call.
            if (selp->bitp()->exists([](const AstNode* subp) {
                    return V3LinkDot::assertCtlRuntimeIndexNode(subp);
                })) {
                if (nonconstantp) *nonconstantp = true;
                return "";
            }
            if (m_statep->forParamed() && selp->bitp()->exists(generatedParameter)) {
                // Late relinking must not expose an un-widthed expression to constant folding.
                if (selp->bitp()->exists([&](const AstVarXRef* refp) {
                        return generatedParameter(refp)
                               && refp->dotted().find("__BRA__") != string::npos;
                    })) {
                    selp->bitp()->v3warn(E_UNSUPPORTED,
                                         "Unsupported: Generate-array-qualified "
                                         "parameter in assertion control scope index.");
                    return "";
                }
                // Constant function evaluation is not available while linking.
                if (selp->bitp()->exists([](const AstFuncRef*) { return true; })) {
                    selp->bitp()->v3warn(E_UNSUPPORTED,
                                         "Unsupported: Function call with a generate-qualified "
                                         "parameter in assertion control scope index.");
                    return "";
                }
                // Relinked names are not widthed yet, so fold as V3Param folds other indices.
                V3Const::constifyParamsNoWarnEdit(selp->bitp());
            }
            // Folding reads, and edits, the values of the parameters the index refers to, which
            // are elaborated only by V3Param. Until then an element name resolves to its array,
            // so the path without the index has the same first scope.
            if (!m_statep->forParamed()
                && selp->bitp()->exists([](const AstNodeVarRef*) { return true; })) {
                return assertControlPath(selp->fromp(), nonconstantp);
            }
            AstNodeExpr* const indexp = V3Const::constifyEdit(selp->bitp()->cloneTree(false));
            AstConst* const constp = VN_CAST(indexp, Const);
            const string base = assertControlPath(selp->fromp(), nonconstantp);
            string path;
            if (!constp || constp->num().isOpaque() || constp->num().isFourState()) {
                if (nonconstantp) *nonconstantp = true;
            } else if (!base.empty()) {
                const string suffix = assertCtlIndexSuffix(constp);
                if (!suffix.empty()) {
                    path = base + suffix;
                } else if (m_statep->forParamed()) {
                    selp->bitp()->v3error(
                        "Assertion control scope index is outside the signed 32-bit "
                        "hierarchy range.");
                }
            }
            VL_DO_DANGLING(pushDeletep(indexp), indexp);
            return path;
        }
        return "";
    }
    void classifyAssertCtlArgs(AstAssertCtlArgs* nodep) {
        // Whether a scope name depends on the instance holding this statement, by how its
        // first name is visible from here (IEEE 1800-2023 23.8): not from $root, a top
        // module, or within the holding scope itself. V3Param copies a module per instance
        // for a class whose scope names depend on it (see AstClass::instanceStateRefp).
        bool dependent = false;
        for (AstNodeExpr* const itemp : nodep->itemspList()) {
            const string path = assertControlPath(itemp);
            const string firstName = path.substr(0, path.find('.'));
            if (firstName == "$root") continue;
            string baddot;
            VSymEnt* okSymp = nullptr;
            const VSymEnt* const firstSymp = m_statep->findAssertCtlDotted(
                itemp->fileline(), m_curSymp, firstName, baddot, okSymp, true);
            // Not found yet, or owned by an instance below the top: not a class, package,
            // $unit, top module or top interface
            if (!firstSymp) dependent = true;
            const VSymEnt* symp = firstSymp;
            for (; symp; symp = symp->parentp()) {
                if (VN_IS(symp->nodep(), NodeModule)) break;
                if (VN_IS(symp->nodep(), Cell)) {
                    if (symp->parentp() != m_statep->rootEntp()) dependent = true;
                    break;
                }
            }
            // Or, outside a class, found differently by the instances of the class's module
            if (firstSymp && !(symp && VN_IS(symp->nodep(), Class)) && VN_IS(m_modp, Class)
                && assertControlFirstVaries(itemp->fileline(), firstName, firstSymp)) {
                dependent = true;
            }
        }
        nodep->instanceDependent(dependent);
    }
    void resolveAssertCtlItem(AstNodeExpr* itemp, AstAssertCtlArgs* argsp,
                              std::unordered_map<string, AstAssertCtlTarget*>& targets) {
        bool nonconstant = false;
        const int errors = V3Error::errorCount();
        const string path = assertControlPath(itemp, &nonconstant);
        if (V3Error::errorCount() != errors) return;
        if (path.empty()) {
            const bool runtimeIndex = itemp->exists([](const AstNodeVarRef* refp) {
                return !refp->varp() || !refp->varp()->isParam();
            });
            if (nonconstant && !runtimeIndex && itemp->exists([](const AstFuncRef* refp) {
                    return V3LinkDot::assertCtlRuntimeIndexNode(refp);
                })) {
                itemp->v3error("Assertion control scope index calls a function that reaches a "
                               "hierarchical name, so is not a constant function call "
                               "(IEEE 1800-2023 13.4.3).");
            } else if (nonconstant) {
                itemp->v3error("Nonconstant index in assertion control scope "
                               "(IEEE 1800-2023 20.11).");
            } else {
                itemp->v3error("Assertion control target must name a scope or assertion "
                               "(IEEE 1800-2023 20.11).");
            }
            return;
        }
        if (assertControlThroughPort(itemp, argsp, path, targets)) return;
        string baddot;
        VSymEnt* okSymp = nullptr;
        VSymEnt* const foundp = m_statep->findAssertCtlDotted(itemp->fileline(), m_curSymp, path,
                                                              baddot, okSymp, true);
        AstNode* const targetp = foundp ? foundp->nodep() : nullptr;
        // A bare $root resolves to the netlist, which is not a scope (IEEE 1800-2023
        // Syntax 20-12)
        if (!isAssertControlTarget(targetp)
            || assertControlThroughClass(itemp->fileline(), m_curSymp, path, foundp)) {
            itemp->v3error("Assertion control target is not a scope or assertion: '"
                           << AstNode::prettyName(path) << "' (IEEE 1800-2023 20.11).");
            return;
        }
        // Share the rooted top component even when the selector has other items or a depth
        // limit. Hierarchical partitions keep per-call diagnostics at the original operand.
        if (!v3Global.opt.hierarchical()) {
            const AstModule* const modp = VN_CAST(m_modp, Module);
            AstModule* const topp = VN_CAST(targetp, Module);
            if (topp && topp->isTop() && foundp->parentp() == m_statep->rootEntp()
                && (VString::startsWith(path, "$root.") || topp == modp)
                && m_statep->assertCtlSites().deferWholeModel(topp, argsp)) {
                return;
            }
        }
        const VSymEnt* ownerSymp = foundp;
        while (ownerSymp && !VN_IS(ownerSymp->nodep(), NodeModule)
               && !VN_IS(ownerSymp->nodep(), Cell)) {
            ownerSymp = ownerSymp->parentp();
        }
        if (ownerSymp && VN_IS(ownerSymp->nodep(), Class)) {
            // Assertion control state is static in the class owning the assertion, this one
            // or another, so the same from every instance and object: reference it through
            // that class
            AssertControlTargetVisitor{
                m_statep->assertCtlSites(), targetp, argsp, "", "", targets, false, false, m_modp};
            return;
        }
        const VSymEnt* instanceSymp = foundp;
        while (instanceSymp
               && !(VN_IS(instanceSymp->nodep(), Cell) || VN_IS(instanceSymp->nodep(), Module))) {
            instanceSymp = instanceSymp->parentp();
        }
        // This statement is resolved once for all instances of its module, from the symbol
        // table of one of them, so name each target by how its first identifier resolves
        // (IEEE 1800-2023 23.6, 23.8):
        // - found within the calling instance: relative to that instance;
        // - found above it, but not at the top: as written, resolved later per instance;
        // - otherwise ($root or a top module name): the absolute path found here.
        const string firstName = path.substr(0, path.find('.'));
        string firstBaddot;
        VSymEnt* firstOkSymp = nullptr;
        const VSymEnt* const firstSymp
            = firstName == "$root"
                  ? nullptr
                  : m_statep->findAssertCtlDotted(itemp->fileline(), m_curSymp, firstName,
                                                  firstBaddot, firstOkSymp, true);
        string instancePath;
        string childPath;
        string firstPath;
        bool absolute = false;
        bool moduleRelative = false;
        // An upward search can find the instance whose symbols resolve this statement; that
        // is local only when named by the module's own name
        const bool firstLocal = firstSymp
                                && assertionRelativeScopePath(firstSymp, m_modSymp, firstPath)
                                && (firstSymp != m_modSymp || firstName == m_modp->origName());
        if (firstLocal && assertionRelativeScopePath(instanceSymp, m_modSymp, instancePath)
            && assertionRelativeScopePath(foundp, m_modSymp, childPath)) {
            // These paths are normalized relative to the module, not the call's block.
            moduleRelative = true;
        } else if (!firstLocal && firstSymp
                   && (VN_IS(firstSymp->nodep(), Cell) || upwardScopeInstance(firstSymp)
                       || assertControlFirstVaries(itemp->fileline(), firstName, firstSymp))) {
            // Upward name, as written from the first identifier, an instance or a scope such
            // as a generate block within one, or found differently by the instances, which
            // the scoped pass resolves for each instance (IEEE 1800-2023 23.8)
            assertControlUpward(itemp, argsp, path, firstName, targets);
            return;
        } else {
            instancePath = assertionScopePath(instanceSymp);
            childPath = assertionScopePath(foundp);
            absolute = true;
        }
        if (absolute && !v3Global.opt.hierarchical() && argsp->itemsp() == itemp && !itemp->nextp()
            && VString::startsWith(path, "$root.")
            && (VN_IS(targetp, Cell) || VN_IS(targetp, GenBlock))) {
            m_statep->assertCtlSites().shareAbsoluteScope(targetp, argsp, instancePath, childPath);
            return;
        }
        AssertControlTargetVisitor{m_statep->assertCtlSites(),
                                   targetp,
                                   argsp,
                                   instancePath,
                                   childPath,
                                   targets,
                                   false,
                                   absolute,
                                   nullptr,
                                   moduleRelative};
    }
    string compoundScopeKey(const AstAssertCtlArgs* argsp) const {
        if (v3Global.opt.hierarchical() || argsp->instanceDependent() || !argsp->itemsp()
            || !argsp->itemsp()->nextp()) {
            return "";
        }
        // A direct child chain from $root cannot depend on the caller's lexical scope.
        // The leading NUL separates compound keys from canonical single-scope paths.
        string key(1, '\0');
        for (AstNodeExpr* const itemp : argsp->itemspList()) {
            const string path = constantAssertCtlPath(itemp);
            if (!VString::startsWith(path, "$root.")) return "";
            VSymEnt* symp = m_statep->rootEntp();
            for (const string& name : VString::split(path.substr(6), '.')) {
                VSymEnt* const childp = symp->findIdFlatNoRef(name);
                if (!childp || childp->parentp() != symp || childp->imported()) return "";
                const AstNode* const scopep = childp->nodep();
                if (!VN_IS(scopep, Module) && !VN_IS(scopep, Cell) && !VN_IS(scopep, GenBlock)) {
                    return "";
                }
                symp = childp;
            }
            key.append(path).push_back('\0');
        }
        return key;
    }
    void visit(AstAssertCtlArgs* nodep) override {
        LINKDOT_VISIT_START();
        checkNoDot(nodep);
        iterateAndNextNull(nodep->levelp());
        if (m_statep->forPrimary()) classifyAssertCtlArgs(nodep);
        // Scope names must not resolve as ordinary value expressions. Resolve them after
        // parameter and generate expansion, but before assertion lowering removes labels.
        if (!m_statep->forParamed()) return;
        // Relinking can expose constant levels used to bound hierarchy traversal.
        AstNodeExpr* const exprp = nodep->levelp();
        if (exprp && !VN_IS(exprp, Const) && !exprp->exists([](const AstNode* subp) {
                if (const AstNodeVarRef* const refp = VN_CAST(subp, NodeVarRef)) {
                    return !refp->varp();
                }
                if (const AstEnumItemRef* const refp = VN_CAST(subp, EnumItemRef)) {
                    return !refp->itemp();
                }
                return VN_IS(subp, NodeFTaskRef) || VN_IS(subp, ParseRef) || VN_IS(subp, Dot)
                       || VN_IS(subp, UnlinkedRef);
            })) {
            V3Const::constifyParamsNoWarnEdit(exprp);
        }
        const AstConst* const levelp = VN_CAST(nodep->levelp(), Const);
        // Unscoped zero is a context operation; scoped zero still selects local sites.
        if (!nodep->scoped() && levelp && !levelp->num().isOpaque() && levelp->num().isEqZero()) {
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        }
        std::unordered_map<string, AstAssertCtlTarget*> targets;
        if (!nodep->scoped()) {
            if (m_assertCtlTops.empty()) {
                for (AstNodeModule* const modp : v3Global.rootp()->modulespList()) {
                    if (modp->isTop()) m_assertCtlTops.push_back(modp);
                }
            }
            if (!v3Global.opt.hierarchical() && m_assertCtlTops.size() == 1) {
                AstNodeModule* const topp = m_assertCtlTops.front();
                m_statep->assertCtlSites().shareAbsoluteScope(topp, nodep, topp->name(),
                                                              topp->name());
            } else {
                for (AstNodeModule* const modp : m_assertCtlTops) {
                    AssertControlTargetVisitor{m_statep->assertCtlSites(),
                                               modp,
                                               nodep,
                                               modp->name(),
                                               modp->name(),
                                               targets,
                                               false,
                                               true};
                }
            }
        }
        const string compoundKey = compoundScopeKey(nodep);
        LinkDotAssertCtlSites& sites = m_statep->assertCtlSites();
        if (compoundKey.empty() || !sites.reuseCompoundScope(compoundKey, nodep)) {
            const int errors = V3Error::errorCount();
            const int warnings = V3Error::warnCount();
            for (AstNodeExpr* const itemp : nodep->itemspList()) {
                resolveAssertCtlItem(itemp, nodep, targets);
            }
            if (!compoundKey.empty() && V3Error::errorCount() == errors
                && V3Error::warnCount() == warnings) {
                sites.rememberCompoundScope(compoundKey, nodep);
            }
        }
        if (nodep->setsp()) flushAssertCtlTargets(nodep, targets);
        if (nodep->itemsp()) {
            AstNode* itemsp = nodep->itemsp()->unlinkFrBackWithNext();
            VL_DO_DANGLING(pushDeletep(itemsp), itemsp);
        }
    }
    // The target of a disable by a plain name in a class with a parameterized super class. Other
    // names in such a class may be linked after V3Param, but V3LinkJump lowers disables before it,
    // so find it in the super classes before their parameters are applied.
    AstNode* findClassDisableTargetp(AstDisable* nodep, const string& name) {
        VSymEnt* foundp = nullptr;
        for (VSymEnt* symp = m_curSymp; symp && !foundp; symp = symp->fallbackp()) {
            foundp = symp->findIdFlat(name);
            // Members of super classes are found before what is around the class
            std::unordered_set<const AstClass*> seenps;  // A class extending itself is an error
            for (AstClass* classp = VN_CAST(symp->nodep(), Class);
                 classp && !foundp && seenps.emplace(classp).second;) {
                const AstClassExtends* extendsp = classp->extendsp();
                while (extendsp && extendsp->isImplements()) {
                    extendsp = VN_AS(extendsp->nextp(), ClassExtends);
                }
                if (!extendsp) break;
                const AstClassRefDType* const refp
                    = VN_CAST(extendsp->dtypep() ? extendsp->dtypep() : extendsp->childDTypep(),
                              ClassRefDType);
                if (!refp || !refp->classp()) {
                    nodep->unsupported(
                        AstNode::prettyNameQ(name) + ", as it may be inherited: class "
                        + classp->prettyNameQ() + " extends a type parameter\n" + nodep->warnMore()
                        + "... Suggest call a task with the disable, declared where "
                        + AstNode::prettyNameQ(name) + " is");
                    return nullptr;
                }
                classp = refp->classp();
                foundp = m_statep->getNodeSym(classp)->findIdFlat(name);
                // Local members are not visible here (IEEE 1800-2023 8.18)
                const AstNodeFTask* const ftaskp
                    = foundp ? VN_CAST(foundp->nodep(), NodeFTask) : nullptr;
                if (ftaskp && ftaskp->isHideLocal()) foundp = nullptr;
            }
        }
        // Then in the modules above that with the class
        for (VSymEnt* symp = m_curSymp; symp && !foundp; symp = symp->parentp()) {
            foundp = symp->findIdFlat(name);
        }
        AstNode* const targetp = foundp ? foundp->nodep() : nullptr;
        if (VN_IS(targetp, Task) || VN_IS(targetp, NodeBlock)) return targetp;
        if (VN_IS(targetp, GenBlock)) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: Generate block referenced by disable");
        } else {
            nodep->targetRefp()->v3error(
                "Can't find definition of block/task: " << AstNode::prettyNameQ(name));
        }
        return nullptr;
    }
    // The module a scope is in, nullptr if in a package; sets viaGenForp if in a generate loop
    static const AstNodeModule* scopeModulep(const VSymEnt* symp, bool* viaGenForp = nullptr) {
        for (; symp; symp = symp->parentp()) {
            const AstGenBlock* const blockp = VN_CAST(symp->nodep(), GenBlock);
            if (blockp && blockp->genforp() && viaGenForp) *viaGenForp = true;
            if (const AstCell* const cellp = VN_CAST(symp->nodep(), Cell)) return cellp->modp();
            if (const AstModule* const modp = VN_CAST(symp->nodep(), Module)) return modp;
        }
        return nullptr;
    }
    // The path to the instance of a disable's target named without a path, if it is in a module
    // above (IEEE 1800-2023 23.8, 23.9): the name of that module. V3Param may specialize it, so
    // V3LinkJump must refer to its variables as to those of another instance. Marks
    // the disable unsupported if that name does not lead there from all instances.
    string upwardDisablePath(AstDisable* nodep, const string& name) {
        bool viaGenFor = false;
        const AstNodeModule* const fromModp = scopeModulep(m_curSymp);
        const AstNodeModule* const targetModp
            = scopeModulep(m_statep->getNodeSym(nodep->targetp())->parentp(), &viaGenFor);
        if (!fromModp || !targetModp || fromModp == targetModp) return "";
        const string target = nodep->targetp()->prettyNameQ();
        if (viaGenFor) nodep->unsupported(target + " in a generate loop of a module above");
        const string modName = targetModp->origName();
        const auto checkScopes = [&](VSymEnt* symp) {
            for (; symp; symp = symp->parentp()) {
                const bool isInst = VN_IS(symp->nodep(), Cell) || VN_IS(symp->nodep(), Module);
                const AstNodeModule* const modp = isInst ? scopeModulep(symp) : nullptr;
                if (modp == targetModp) return;
                if ((modp && modp->origName() == modName) || symp->findIdFallback(modName)) {
                    nodep->unsupported(target + " in a module above, whose name "
                                       + AstNode::prettyNameQ(modName)
                                       + " is also declared in between");
                }
            }
        };
        checkScopes(m_curSymp);
        std::unordered_set<const AstNode*> targetps{nodep->targetp()};
        for (VSymEnt* const instSymp : m_statep->moduleInstanceSyms(fromModp)) {
            const VSymEnt* foundp = nullptr;
            for (VSymEnt* symp = instSymp; symp && !foundp; symp = symp->parentp()) {
                foundp = symp->findIdFlat(name);
            }
            if (!foundp || foundp->nodep() != nodep->targetp()) {
                nodep->unsupported(target + " in a module above, as another instance of "
                                   + fromModp->prettyNameQ() + " finds another one");
            }
            if (nodep->unsupported().empty()) checkScopes(instSymp);
            // V3LinkJump reports it only if it matters for a target, so let it see each
            if (foundp && (VN_IS(foundp->nodep(), Task) || VN_IS(foundp->nodep(), NodeBlock))
                && targetps.emplace(foundp->nodep()).second) {
                AstDisable* const otherp = new AstDisable{nodep->fileline(), nullptr};
                otherp->targetp(foundp->nodep());
                otherp->unsupported(nodep->unsupported());
                nodep->addNextHere(otherp);
            }
        }
        return modName;
    }
    // Whether a path from each instance of the current module leads to that instance itself
    bool isOwnInstancePath(AstNode* targetp, const string& path) {
        const AstNodeModule* const modp = scopeModulep(m_curSymp);
        if (!modp || scopeModulep(m_statep->getNodeSym(targetp)->parentp()) != modp) return false;
        const string::size_type pos = path.find('.');
        const string firstName = path.substr(0, pos);
        const auto isInstance = [](const VSymEnt* symp) {
            return VN_IS(symp->nodep(), Cell) || VN_IS(symp->nodep(), Module);
        };
        for (VSymEnt* symp = m_curSymp; symp; symp = symp->parentp()) {
            if (symp->findIdFlat(firstName)) return false;  // Leads down
            if (isInstance(symp)) break;
        }
        const std::vector<VSymEnt*>& instSymps = m_statep->moduleInstanceSyms(modp);
        for (VSymEnt* const instSymp : instSymps) {
            // Look up the first name (IEEE 1800-2023 23.8), then follow the others down
            VSymEnt* symp = firstName == "$root" ? m_statep->rootEntp() : instSymp;
            while (symp && firstName != "$root") {
                // For a module above, its own name goes before those in it
                const bool isNamed
                    = isInstance(symp) && scopeModulep(symp)->origName() == firstName;
                if (isNamed && symp != instSymp) break;
                if (VSymEnt* const foundp = symp->findIdFlat(firstName)) {
                    symp = foundp;
                    break;
                }
                if (isNamed) break;
                symp = symp->parentp();
            }
            for (string::size_type at = pos; symp && at != string::npos;) {
                const string::size_type next = path.find('.', at + 1);
                symp = symp->findIdFlat(path.substr(at + 1, next - at - 1));
                at = next;
            }
            if (symp != instSymp) return false;
        }
        return !instSymps.empty();
    }
    void visit(AstDisable* nodep) override {
        LINKDOT_VISIT_START();
        checkNoDot(nodep);
        if (!nodep->unsupported().empty()) {
            if (nodep->targetp()) return;  // Added by upwardDisablePath, for V3LinkJump
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: disable of " << nodep->unsupported());
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        }
        bool hasPartSelect = false;
        const string targetPath
            = nodep->targetRefp() ? extractDottedPath(nodep->targetRefp(), hasPartSelect) : "";
        VL_RESTORER_COPY(m_ds);
        m_ds.init(m_curSymp);
        m_ds.m_dotPos = DP_FIRST;
        m_ds.m_disablep = nodep;
        if (m_insideClassExtParam && VN_IS(nodep->targetRefp(), ParseRef)) {
            nodep->targetp(findClassDisableTargetp(nodep, targetPath));
        } else {
            iterateChildren(nodep);
        }
        if (nodep->targetRefp()) {
            if (AstTaskRef* const taskRefp = VN_CAST(nodep->targetRefp(), TaskRef)) {
                nodep->targetp(taskRefp->taskp());
            } else if (!VN_IS(nodep->targetRefp(), ParseRef)) {
                // If it is a ParseRef, either it couldn't be linked or it is linked to a block
                nodep->v3warn(E_UNSUPPORTED, "Node of type "
                                                 << nodep->targetRefp()->prettyTypeNameQ()
                                                 << " referenced by disable");
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                return;
            }
            if (nodep->targetp()) {
                nodep->targetRefp()->unlinkFrBack()->deleteTree();
                nodep->targetPath(targetPath);  // For V3EmitV to emit it as written
                if (!hasPartSelect) {
                    const string instancePath
                        = targetPath.find('.') == string::npos
                              ? upwardDisablePath(nodep, targetPath)
                              : targetInstancePath(m_lexicalPaths, nodep->targetp(), targetPath);
                    if (!instancePath.empty()
                        && !isOwnInstancePath(nodep->targetp(), instancePath)) {
                        // Keep only the instance prefix so V3LinkJump can reference the selected
                        // instance's process queue without reparsing the disable target.
                        nodep->targetRefp(
                            new AstVarXRef{nodep->fileline(), "", instancePath, VAccess::READ});
                    }
                }
            }
        }
    }
    void visitPackageImportOrExport(AstNode* nodep) {
        // No longer needed
        LINKDOT_VISIT_START();
        checkNoDot(nodep);
        if (m_statep->forParamed()) VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    void visit(AstPackageImport* nodep) override {
        // IEEE 1800-2023 26.3: An explicit import is illegal if the identifier is declared in
        // the same scope or explicitly imported from another package. Not checked in $unit,
        // shared by files that may be separate compilation units.
        if (m_statep->forPrimary() && nodep->name() != "*" && m_curSymp != m_statep->dunitEntp()) {
            const VSymEnt* const impp
                = m_statep->getNodeSym(nodep->packagep())->findIdFlatNoRef(nodep->name());
            const VSymEnt* const foundp = m_curSymp->findIdFlat(nodep->name());
            if (impp && foundp && foundp->nodep() != impp->nodep()) {
                nodep->v3error("Explicit import of '"
                               << nodep->packagep()->prettyName() << "::" << nodep->prettyName()
                               << "' conflicts with a declaration or import of the same name"
                                  " in the same scope (IEEE 1800-2023 26.3)\n"
                               << nodep->warnContextPrimary() << '\n'
                               << foundp->nodep()->warnOther()
                               << "... Location of other declaration\n"
                               << foundp->nodep()->warnContextSecondary());
            }
        }
        visitPackageImportOrExport(nodep);
    }
    void visit(AstPackageExport* nodep) override { visitPackageImportOrExport(nodep); }
    void visit(AstPackageExportStarStar* nodep) override { visitPackageImportOrExport(nodep); }
    void visit(AstCellRef* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        iterateChildren(nodep);
    }
    void visit(AstCellArrayRef* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        // Expression already iterated
    }
    void visit(AstUnlinkedRef* nodep) override {
        LINKDOT_VISIT_START();
        UINFO(5, indent() << "visit " << nodep);
        // No need to iterate, if we have a UnlinkedVarXRef, we're already done
    }
    void visit(AstStmtExpr* nodep) override {
        LINKDOT_VISIT_START();
        checkNoDot(nodep);
        // Check if nodep represents a super.new call;
        if (AstNew* const newExprp = VN_CAST(nodep->exprp(), New)) {
            // in this case it was already linked, so it doesn't have a super reference
            m_explicitSuperNewp = newExprp;
        } else if (const AstDot* const dotp = VN_CAST(nodep->exprp(), Dot)) {
            if (isDotSuperReference(dotp)) {
                if (AstNew* const newExprp = VN_CAST(dotp->rhsp(), New)) {
                    m_explicitSuperNewp = newExprp;
                }
            }
        }
        iterateChildren(nodep);
    }

    void visit(AstIfaceRefDType* nodep) override {
        if (nodep->user3SetOnce()) return;
        LINKDOT_VISIT_START();
        // The modport of a type not of an interface variable, as of a typedef or a type
        // parameter value, is part of the type (IEEE 1800-2023 25.9)
        if (nodep->isModport() && !nodep->modportp() && nodep->ifaceViaCellp()
            && m_statep->existsNodeSym(nodep->ifaceViaCellp())) {
            m_statep->linkModport(nodep, m_statep->getNodeSym(nodep->ifaceViaCellp()));
        }
        if (nodep->paramsp()) {
            // If there is no parameters, there is no need to visit this node.
            AstIface* const ifacep = nodep->ifacep();
            UASSERT_OBJ(ifacep, nodep, "Port parameters of AstIfaceRefDType without ifacep()");
            if (ifacep->dead()) return;
            checkNoDot(nodep);
            VL_RESTORER_CLEAR(m_usedPins);
            VL_RESTORER(m_pinSymp);
            m_pinSymp = m_statep->getNodeSym(ifacep);
            iterateAndNextNull(nodep->paramsp());
        }
    }

    void visit(AstAttrOf* nodep) override { iterateChildren(nodep); }
    // A cast may start a dotted expression: HERE type'(expr) . member_or_method, also a cast to
    // a type reference, type(expr)'(expr), which is parsed as a cast already
    // (IEEE 1800-2023 A.8.4 footnote 45)
    void visitCast(AstNodeExpr* nodep) {
        if (nodep->user3SetOnce()) return;
        LINKDOT_VISIT_START();
        const bool dotLhs = m_ds.m_dotPos == DP_FIRST;
        if (!dotLhs) checkNoDot(nodep);
        {
            VL_RESTORER_COPY(m_ds);
            m_ds.init(m_curSymp);
            iterateChildren(nodep);
        }
        if (dotLhs) m_ds.m_dotPos = DP_MEMBER;
    }
    void visit(AstCastParse* nodep) override { visitCast(nodep); }
    void visit(AstCast* nodep) override { visitCast(nodep); }

    void visit(AstAssignW* nodep) override {
        LINKDOT_VISIT_START();
        checkNoDot(nodep);
        VL_RESTORER(m_replaceWithAlias);
        if (nodep->user2()) m_replaceWithAlias = false;
        // The left-hand side first, as it declares an implicit net there (IEEE 1800-2023 6.10)
        iterateAndNextNull(nodep->lhsp());
        iterateAndNextNull(nodep->rhsp());
        iterateAndNextNull(nodep->timingControlp());
        iterateAndNextNull(nodep->strengthSpecp());
    }
    void visit(AstNodeProcedure* nodep) override {
        LINKDOT_VISIT_START();
        checkNoDot(nodep);
        VL_RESTORER(m_procp);
        m_procp = nodep;
        iterateChildren(nodep);
    }

    void visit(AstTypedef* nodep) override {
        VL_RESTORER(m_resolvingTypedef)
        m_resolvingTypedef = true;
        VL_RESTORER(m_declFlp);
        VL_RESTORER(m_declSymp);
        declarationAt(nodep->fileline());
        iterateChildren(nodep);
    }

    void visit(AstParamTypeDType* nodep) override {
        VL_RESTORER(m_inClassHeader);
        m_inClassHeader = inClassPorts(nodep);
        iterateChildren(nodep);
    }
    // Whether a parameter 'nodep' of the current class is in its parameter ports, which, unlike
    // the class body, precede 'extends'
    bool inClassPorts(const AstNode* nodep) const {
        const AstClass* const classp = VN_CAST(m_modp, Class);
        if (!classp) return false;
        const AstClassExtends* const extendsp = classp->extendsp();
        // Compare by token, as an included file may supply either
        if (extendsp) return nodep->fileline()->tokenNum() < extendsp->fileline()->tokenNum();
        // Without one, a port is a parameter others may override
        if (const AstVar* const varp = VN_CAST(nodep, Var)) return varp->isGParam();
        return VN_AS(nodep, ParamTypeDType)->isGParam();
    }
    // Record the qualifier 'nodep' of a specialization, resolved past a class whose bases may
    // declare it, for checkHidableScopes. 'isType' if it qualifies a type, which, unresolved, is
    // deferred to V3Param without a report.
    void recordHidableScope(const AstNode* nodep, VSymEnt* lookSymp, const VSymEnt* foundp,
                            bool isType) {
        AstClass* classp = VN_AS(m_modp, Class);
        // Only specializations of a class template are elaborated, where the qualifier is not
        // found as usual
        const bool inTemplate = inClassTemplate(classp);
        if (!foundp) {
            if (!isType || inTemplate) return;
            for (const VSymEnt* symp = m_statep->getNodeSym(classp);
                 symp && VN_IS(symp->nodep(), Class); symp = symp->parentp()) {
                if (m_statep->baseMayDeclare(VN_AS(symp->nodep(), Class), nodep->name())) {
                    nodep->v3warn(E_UNSUPPORTED,
                                  "Unsupported: Parameterized class qualified by "
                                      << nodep->prettyNameQ()
                                      << ", which is not declared outside base classes.");
                    break;
                }
            }
            return;
        }
        // A class's header precedes its own base classes, so only enclosing classes' bases count
        if (m_inClassHeader) {
            classp = VN_CAST(m_statep->getNodeSym(classp)->parentp()->nodep(), Class);
        }
        if (!classp) return;
        // A nearer declaration, or a base class's by 'type()' or other than as a class scope,
        // may name it, so it is not checked, but reported for a type
        const char* hiderp = nullptr;
        for (VSymEnt* symp = lookSymp; symp; symp = symp->fallbackp()) {
            // A class's header precedes its members
            if (m_inClassHeader && symp->nodep() == m_modp) continue;
            const VSymEnt* const entp = symp->findIdFlat(nodep->name());
            if (entp == foundp) break;
            if (entp) {
                hiderp = "a nearer declaration";
                break;
            }
        }
        // Record how many enclosing classes the qualifier resolved past, to resolve it again
        // after V3Param
        int level = 0;
        for (VSymEnt* symp = m_statep->getNodeSym(classp);
             !hiderp && symp && VN_IS(symp->nodep(), Class)
             && symp->findIdFlat(nodep->name()) != foundp;
             symp = symp->parentp()) {
            const VSymEnt* const basep
                = inheritedScope(VN_AS(symp->nodep(), Class), nodep->name());
            if (basep && (!isClassScope(basep->nodep()) || isTypeofDecl(basep->nodep()))) {
                hiderp = "a base class";
            }
            ++level;
        }
        if (!hiderp || (isType && inTemplate)) {
            // In a class template, reported for its specializations only
            AstClass* const recordp = inTemplate ? VN_AS(m_modp, Class) : classp;
            recordp->addHidableScope(
                nodep->name(), {nodep->fileline(), level, isType, hiderp, recordp != classp});
        } else if (isType) {
            reportHidden(nodep->fileline(), nodep->name(), hiderp);
        }
    }
    static void reportHidden(FileLine* flp, const string& name, const char* hiderp) {
        flp->v3warn(E_UNSUPPORTED, "Unsupported: Parameterized class qualified by "
                                       << AstNode::prettyNameQ(name) << ", which " << hiderp
                                       << " also declares.");
    }
    // Whether 'classp' is, or is within, a class with parameters
    bool inClassTemplate(AstClass* classp) const {
        for (const VSymEnt* symp = m_statep->getNodeSym(classp);
             symp && VN_IS(symp->nodep(), Class); symp = symp->parentp()) {
            if (VN_AS(symp->nodep(), Class)->hasGParam()) return true;
        }
        return false;
    }
    // Whether declaration 'nodep' is of the type of an expression, as 'typedef type(e) X'
    static bool isTypeofDecl(const AstNode* nodep) {
        const AstNode* childp = nullptr;
        if (const AstTypedef* const typedefp = VN_CAST(nodep, Typedef)) {
            childp = typedefp->childDTypep();
        } else if (const AstParamTypeDType* const ptypep = VN_CAST(nodep, ParamTypeDType)) {
            childp = ptypep->childDTypep();
            if (const AstRequireDType* const reqp = VN_CAST(childp, RequireDType)) {
                childp = reqp->lhsp();
            }
        }
        const AstRefDType* const refp = VN_CAST(childp, RefDType);
        return refp && refp->typeofp();
    }
    // Whether a declaration 'nodep' can be a class scope; a typedef unless its type is known
    // not to be a class
    static bool isClassScope(const AstNode* nodep) {
        if (const AstTypedef* const typedefp = VN_CAST(nodep, Typedef)) {
            const AstNodeDType* const dtypep
                = typedefp->subDTypep() ? typedefp->subDTypep() : typedefp->childDTypep();
            const AstNodeDType* const skipp = dtypep ? dtypep->skipRefOrNullp() : nullptr;
            return !skipp || VN_IS(skipp, ClassRefDType);
        }
        return VN_IS(nodep, Class) || VN_IS(nodep, ParamTypeDType);
    }
    // The class or package a class scope declaration 'symp' names, or nullptr if not known
    const AstNode* scopeTarget(const VSymEnt* symp) const {
        const AstNodeDType* dtypep = nullptr;
        if (const AstTypedef* const typedefp = VN_CAST(symp->nodep(), Typedef)) {
            dtypep = typedefp->subDTypep() ? typedefp->subDTypep() : typedefp->childDTypep();
        } else if (const AstParamTypeDType* const ptypep
                   = VN_CAST(symp->nodep(), ParamTypeDType)) {
            dtypep = ptypep->subDTypep() ? ptypep->subDTypep() : ptypep->childDTypep();
        } else {
            return symp->nodep();
        }
        const AstClassRefDType* const refp
            = dtypep ? VN_CAST(dtypep->skipRefOrNullp(), ClassRefDType) : nullptr;
        return refp ? refp->classp() : nullptr;
    }
    // The class scope or package 'name' resolved to from class 'symp' before V3Param, given
    // the number of enclosing classes 'level' it resolved past
    const VSymEnt* lexicalScope(VSymEnt* symp, const string& name, int level) const {
        for (; symp && VN_IS(symp->nodep(), Class); symp = symp->parentp(), --level) {
            if (level == 0) return symp->findIdFlat(name);
        }
        // Not found means a package, which a base class declaration never names
        return symp ? symp->findIdFallback(name) : nullptr;
    }
    // Whether 'nodep' is a local class member, which a derived class cannot see
    static bool isLocalMember(const AstNode* nodep) {
        if (const AstTypedef* const typedefp = VN_CAST(nodep, Typedef)) {
            return typedefp->isHideLocal();
        }
        if (const AstVar* const varp = VN_CAST(nodep, Var)) return varp->isHideLocal();
        if (const AstNodeFTask* const ftaskp = VN_CAST(nodep, NodeFTask)) {
            return ftaskp->isHideLocal();
        }
        return false;
    }
    // The base class member that 'name' in a class extending 'classp' resolves to, skipping
    // the members a derived class cannot see (IEEE 1800-2023 8.18)
    const VSymEnt* inheritedScope(const AstClass* classp, const string& name) {
        const auto pair = m_inheritedScopes[classp].emplace(name, nullptr);
        if (!pair.second) return pair.first->second;
        const VSymEnt* resultp = nullptr;
        for (const AstClassExtends* extendsp = classp->extendsp(); extendsp;
             extendsp = VN_AS(extendsp->nextp(), ClassExtends)) {
            // Nothing is inherited through 'implements' (IEEE 1800-2023 8.26.3)
            if (extendsp->isImplements()) continue;
            ++m_statHidableSteps;
            // Before V3Param, a specialization's class template
            const AstNodeDType* const dtypep
                = extendsp->dtypep() ? extendsp->dtypep() : extendsp->childDTypep();
            const AstClassRefDType* const refp = VN_CAST(dtypep, ClassRefDType);
            if (!refp) continue;  // A type parameter, or already reported
            AstClass* const basep = refp->classp();
            const VSymEnt* const foundp = m_statep->getNodeSym(basep)->findIdFlat(name);
            if (!foundp) continue;
            resultp = isLocalMember(foundp->nodep()) ? inheritedScope(basep, name) : foundp;
            if (resultp) break;
        }
        m_inheritedScopes[classp][name] = resultp;
        return resultp;
    }
    // Report a qualifier of a specialization in 'nodep', resolved before V3Param, that a base
    // class declares otherwise; normal scope resolution would bind that (IEEE 1800-2023 23.7.1)
    void checkHidableScopes(AstClass* nodep) {
        for (const auto& itr : nodep->hidableScopes()) {
            if (itr.second.m_hiderp) {
                reportHidden(itr.second.m_flp, itr.first, itr.second.m_hiderp);
                continue;
            }
            // A use in the header resolves from the enclosing class
            VSymEnt* const fromSymp = itr.second.m_header ? m_statep->getNodeSym(nodep)->parentp()
                                                          : m_statep->getNodeSym(nodep);
            for (VSymEnt* symp = fromSymp; symp && VN_IS(symp->nodep(), Class);
                 symp = symp->parentp()) {
                ++m_statHidableSteps;
                const VSymEnt* const ownp = symp->findIdFlat(itr.first);
                // A declaration in the class itself is what the qualifier was resolved to
                if (ownp && !ownp->imported() && isClassScope(ownp->nodep())) break;
                const VSymEnt* const foundp
                    = inheritedScope(VN_AS(symp->nodep(), Class), itr.first);
                if (!foundp) continue;
                // Compare the classes the declarations name, now specialized
                const VSymEnt* const lexicalp
                    = lexicalScope(fromSymp, itr.first, itr.second.m_level);
                // As for a nearer one, a declaration by 'type()' or other than as a class scope
                // is not checked for an expression
                if (!itr.second.m_isType
                    && (isTypeofDecl(foundp->nodep()) || !isClassScope(foundp->nodep()))) {
                    break;
                }
                const AstNode* const targetp = scopeTarget(foundp);
                if (!targetp || !lexicalp || targetp != scopeTarget(lexicalp)) {
                    reportHidden(itr.second.m_flp, itr.first, "a base class");
                }
                break;
            }
        }
    }
    void visit(AstNode* nodep) override {
        VL_RESTORER(m_inPackedArray);
        if (VN_IS(nodep, PackArrayDType)) {
            m_inPackedArray = true;
        } else if (!m_inPackedArray) {
            LINKDOT_VISIT_START();
            checkNoDot(nodep);
        }
        iterateChildren(nodep);
    }

    void resolveVarAliases() {
        VL_RESTORER(m_curSymp);
        VL_RESTORER(m_modSymp);
        for (const auto& pair : m_statep->varAliases()) {
            AstAlias* const aliasp = pair.first;
            m_curSymp = m_modSymp = pair.second;
            iterateAndNextNull(aliasp->itemsp());  // Replaces each VarXRef with a VarRef
            AstVarScope* firstp = nullptr;
            for (AstNodeExpr* const itemp : aliasp->itemspList()) {
                const AstVarRef* const refp = VN_CAST(itemp, VarRef);
                UASSERT_OBJ(refp, itemp, "Unresolved alias item");
                if (firstp) {
                    LinkDotScopeVisitor::setVarAlias(firstp, refp->varScopep());
                } else {
                    firstp = refp->varScopep();
                }
            }
            VL_DO_DANGLING(pushDeletep(aliasp->unlinkFrBack()), aliasp);
        }
    }

public:
    // CONSTRUCTORS
    LinkDotResolveVisitor(AstNetlist* rootp, LinkDotState* statep)
        : m_statep{statep} {
        UINFO(4, __FUNCTION__ << ": ");

        // Note: no need to clear user3 on ledger entries here.
        // VNUser3InUse (m_inuser3) already logically clears user3 on all
        // nodes via the generation counter.  The ledger may also hold stale
        // refp pointers to deleted AST nodes, so iterating it is unsafe.

        // Before any reference is replaced with the variable it aliases
        resolveVarAliases();
        iterate(rootp);
        const std::map<std::string, AstNodeModule*> modulesToRevisit
            = std::move(m_modulesToRevisit);
        m_lastDeferredp = nullptr;
        for (auto& p : modulesToRevisit) {
            AstNodeModule* const modp = p.second;
            modp->foreach([](AstNode* const nodep) { nodep->user3(false); });
            iterate(modp);
        }
        std::unordered_set<const AstClass*> checked;
        for (AstClass* const classp : m_hidableClasses) {
            if (checked.emplace(classp).second) checkHidableScopes(classp);
        }
        // A wildcard export only exports names its package references (IEEE 1800-2023 26.6)
        std::stable_sort(m_wildcardExportRefs.begin(), m_wildcardExportRefs.end(),
                         [](const WildcardExportRef& a, const WildcardExportRef& b) {
                             return a.fileline->operatorCompare(*b.fileline) < 0;
                         });
        for (const WildcardExportRef& ref : m_wildcardExportRefs) {
            if (ref.foundp->exportedWildcardp()->referenced() || foundOtherwise(ref)) continue;
            const AstNode* const declp = ref.foundp->nodep();
            const AstNode* const exporterp = ref.foundp->exporterp()->nodep();
            ref.fileline->v3error("Reference to "
                                  << declp->prettyNameQ() << " through the wildcard"
                                  << " export of package " << exporterp->prettyNameQ() << ", but "
                                  << exporterp->prettyNameQ()
                                  << " does not reference it, so does not export it"
                                     " (IEEE 1800-2023 26.6)");
        }
    }
    ~LinkDotResolveVisitor() override {
        V3Stats::addStatSum("LinkDot, Sequence method clock comparisons", m_statSeqClockCompares);
        if (m_statep->forParamed()) {
            V3Stats::addStat("LinkDot, Hidable scope class searches", m_statHidableSteps);
        }
    }
};

//######################################################################
// Link class functions

void V3LinkDot::dumpSubstep(const string& name) {
    if (dumpTreeEitherLevel() >= 9) {
        V3Global::dumpCheckGlobalTree(name);
    } else if (debug() >= 5) {  // on high dbg level, dump even if not explicitly told to
        v3Global.rootp()->dumpTreeFile(v3Global.debugFilename(name + ".tree"));
    }
}

bool V3LinkDot::pathSegments(AstNode* pathp, PathSegments& segs) {
    if (const AstDot* const dotp = VN_CAST(pathp, Dot)) {
        return pathSegments(dotp->lhsp(), segs) && pathSegments(dotp->rhsp(), segs);
    }
    if (const AstParseRef* const refp = VN_CAST(pathp, ParseRef)) {
        segs.emplace_back(refp->name(), nullptr);
        return true;
    }
    AstSelBit* const selp = VN_CAST(pathp, SelBit);
    const AstParseRef* const fromp = selp ? VN_CAST(selp->fromp(), ParseRef) : nullptr;
    if (!fromp) return false;
    // An index of constants only is known before V3Param, so is folded here
    const bool constants = !selp->bitp()->exists([](const AstNode* nodep) {
        return !VN_IS(nodep, Const) && !VN_IS(nodep, NodeUniop) && !VN_IS(nodep, NodeBiop)
               && !VN_IS(nodep, NodeTriop);
    });
    if (constants) V3Const::constifyParamsEdit(selp->bitp());  // bitp may change
    segs.emplace_back(fromp->name(), selp->bitp());
    return true;
}

// Whether a call reaches a hierarchical name, itself or in a function it calls, which a constant
// function may not (IEEE 1800-2023 13.4.3). Each function is scanned once.
static bool assertCtlHierarchicalCall(const AstNodeFTaskRef* refp,
                                      std::unordered_set<const AstNodeFTask*>& scanned) {
    if (!refp->dotted().empty()) return true;
    const AstNodeFTask* const taskp = refp->taskp();
    if (!taskp || !scanned.emplace(taskp).second) return false;
    return taskp->exists([&](const AstNode* nodep) {
        if (const AstNodeFTaskRef* const callp = VN_CAST(nodep, NodeFTaskRef)) {
            return assertCtlHierarchicalCall(callp, scanned);
        }
        return VN_IS(nodep, VarXRef) || VN_IS(nodep, Dot);
    });
}

bool V3LinkDot::assertCtlRuntimeIndexNode(const AstNode* nodep) {
    if (const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef)) {
        return !refp->varp() || !refp->varp()->isParam();
    }
    // A call folds only as a constant function; arguments are checked separately
    if (const AstFuncRef* const refp = VN_CAST(nodep, FuncRef)) {
        std::unordered_set<const AstNodeFTask*> scanned;
        return assertCtlHierarchicalCall(refp, scanned);
    }
    if (VN_IS(nodep, NodeFTaskRef) || !nodep->isPredictOptimizable()) return true;
    if (!nodep->isSystemFunc()) return false;
    // Predictability is not enough: sampled values and context queries are runtime
    // functions even with constant inputs. Allow the constant numeric system functions
    // and compilation-unit queries; their operand values are checked separately.
    return !VN_IS(nodep, NodeSystemUniopD) && !VN_IS(nodep, NodeSystemBiopD)
           && !VN_IS(nodep, BitsToRealD) && !VN_IS(nodep, CLog2) && !VN_IS(nodep, CountBits)
           && !VN_IS(nodep, CountOnes) && !VN_IS(nodep, ISToRD) && !VN_IS(nodep, IToRD)
           && !VN_IS(nodep, IsUnbounded) && !VN_IS(nodep, IsUnknown) && !VN_IS(nodep, OneHot)
           && !VN_IS(nodep, OneHot0) && !VN_IS(nodep, RealToBits) && !VN_IS(nodep, RToIRoundS)
           && !VN_IS(nodep, RToIS) && !VN_IS(nodep, Signed) && !VN_IS(nodep, TimeUnit)
           && !VN_IS(nodep, Unsigned);
}

void V3LinkDot::linkDotGuts(AstNetlist* rootp, VLinkDotStep step) {
    VIsCached::clearCacheTree();  // Avoid using any stale isPure
    dumpSubstep("prelinkdot");
    LinkDotState state{rootp, step};

    { LinkDotFindVisitor{rootp, &state}; }
    dumpSubstep("prelinkdot-find");

    { LinkDotFindIfaceVisitor{rootp, &state}; }
    dumpSubstep("prelinkdot-findiface");
    state.linkShadowed();

    if (step == LDS_SCOPED) {
        // Well after the initial link when we're ready to operate on the flat design,
        // process AstScope's.  This needs to be separate pass after whole hierarchy graph created.
        { LinkDotScopeVisitor{rootp, &state}; }
        v3Global.assertScoped(true);
        dumpSubstep("prelinkdot-scoped");
    } else {
        // Initial link stage, resolve parameters and interfaces
        { LinkDotParamVisitor{rootp, &state}; }
        dumpSubstep("prelinkdot-param");
    }
    state.dumpSelf("prelinkdot");
    state.computeIfaceModSyms();
    state.computeIfaceVarSyms();
    state.computeScopeAliases();
    state.dumpSelf("linkdot-preresolve");
    state.indexAssertCtlSites(rootp);
    // The final symbol dump still refers to inline scopes queued for deletion by the resolver.
    const LinkDotResolveVisitor visitor{rootp, &state};
    state.attachAssertCtlSites();
    state.dumpSelf("linkdot-done");
    if (v3Global.opt.stats()) {
        V3Stats::addStatSum("LinkDot, Imported symbols", state.symsp()->importedCount());
        V3Stats::addStatSum("LinkDot, Base declaration searches", state.statBaseMayDeclare());
        V3Stats::addStatSum("LinkDot, Same-named generate entries linked",
                            state.statAlternativesLinked());
        static const char* const stepNames[] = {"primary", "paramed", "scoped"};
        V3Stats::addStat("LinkDot, Interface symbols imported, "s + stepNames[step],
                         state.symsp()->ifaceImports());
        V3Stats::addStatSum("LinkDot, Wildcard import indexes", state.symsp()->wildIndexBuilds());
        V3Stats::addStatSum("LinkDot, Wildcard import index entries peak",
                            state.symsp()->wildIndexEntriesPeak());
        V3Stats::addStatSum("LinkDot, Wildcard import package lookups",
                            state.symsp()->wildPackageLookups());
    }
}

void V3LinkDot::linkDotPrimary(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    linkDotGuts(nodep, LDS_PRIMARY);
    V3Global::dumpCheckGlobalTree("linkdot", 0, dumpTreeEitherLevel() >= 6);
}

void V3LinkDot::linkDotParamed(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    linkDotGuts(nodep, LDS_PARAMED);
    V3Global::dumpCheckGlobalTree("linkdotparam", 0, dumpTreeEitherLevel() >= 3);
}

void V3LinkDot::linkDotScope(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    linkDotGuts(nodep, LDS_SCOPED);
    // Every assertion control site of possibly another elaboration is now kept or removed
    if (v3Global.hasAssertCtlReads()) {
        UASSERT_OBJ(
            !nodep->exists([](const AstVarXRef* refp) { return refp->assertCtlOptional(); }),
            nodep, "Assertion control site left unresolved");
    }
    V3Global::dumpCheckGlobalTree("linkdot", 0, dumpTreeEitherLevel() >= 3);
}

string V3LinkDot::nodeTextType(AstNode* nodep) { return LinkDotState::nodeTextType(nodep); }
