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
// NO EDITS: Don't replace or delete nodes, as the parser symbol table
//           has pointers into the ast tree.
//
// LINK TRANSFORMATIONS:
//      Top-down traversal
//          Cells:
//              Read module if needed
//              Link to module that instantiates it
//          Bind to a module:
//              Add the bound instances to the module
//          Bind to an instance path, once all cells are linked:
//              Add to the instance's module a parameter, '__Vbind<n>', enabling the bound
//              instances under a generate if, and replace the bind with a defparam setting
//              the parameter on that instance only. V3Param then specializes the instance,
//              and the modules above it on the path.
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3LinkCells.h"

#include "V3Control.h"
#include "V3Graph.h"
#include "V3LinkDot.h"
#include "V3Parse.h"
#include "V3Stats.h"
#include "V3SymTable.h"

#include <unordered_map>
#include <unordered_set>
#include <vector>

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// Graph subclasses

class LinkCellsGraph final : public V3Graph {
public:
    LinkCellsGraph() = default;
    ~LinkCellsGraph() override = default;
    void loopsMessageCb(V3GraphVertex* vertexp, V3EdgeFuncP edgeFuncp) override;
};

class LinkCellsVertex final : public V3GraphVertex {
    VL_RTTI_IMPL(LinkCellsVertex, V3GraphVertex)
    AstNodeModule* const m_modp;  // Module this vertex represents

public:
    LinkCellsVertex(V3Graph* graphp, AstNodeModule* modp)
        : V3GraphVertex{graphp}
        , m_modp{modp} {}
    ~LinkCellsVertex() override = default;
    AstNodeModule* modp() const VL_MT_STABLE { return m_modp; }
    string name() const override VL_MT_STABLE { return cvtToHex(modp()) + ' ' + modp()->name(); }
    FileLine* fileline() const override { return modp()->fileline(); }
    // Recursive modules get space for maximum recursion
    uint32_t rankAdder() const override {
        return m_modp->recursiveClone() ? (1 + v3Global.opt.moduleRecursionDepth()) : 1;
    }
};

class LibraryVertex final : public V3GraphVertex {
    VL_RTTI_IMPL(LibraryVertex, V3GraphVertex)
public:
    explicit LibraryVertex(V3Graph* graphp)
        : V3GraphVertex{graphp} {}
    ~LibraryVertex() override = default;
    string name() const override VL_MT_STABLE { return "*LIBRARY*"; }
};

class CellEdge final : public V3GraphEdge {
    VL_RTTI_IMPL(CellEdge, V3GraphEdge)
    AstCell* const m_cellp;  // Cell this edge represents

public:
    CellEdge(V3Graph* graphp, V3GraphVertex* fromp, V3GraphVertex* top, int weight, bool cutable,
             AstCell* cellp)
        : V3GraphEdge{graphp, fromp, top, weight, cutable}
        , m_cellp{cellp} {}
    AstCell* cellp() const { return m_cellp; }
    string name() const override VL_MT_STABLE {
        return cellp() ? cvtToHex(cellp()) + ' ' + cellp()->name() : "";
    }
};

void LinkCellsGraph::loopsMessageCb(V3GraphVertex* vertexp, V3EdgeFuncP edgeFuncp) {
    if (const LinkCellsVertex* const vvertexp = vertexp->cast<LinkCellsVertex>()) {
        vvertexp->modp()->v3warn(E_UNSUPPORTED,
                                 "Unsupported: Recursive multiple modules (module instantiates "
                                 "something leading back to itself): "
                                     << vvertexp->modp()->prettyNameQ() << '\n'
                                     << vvertexp->modp()->warnMore()
                                     << "... note: self-recursion (module instantiating itself "
                                        "directly) is supported.");
        V3Error::abortIfErrors();
    } else {  // Everything should match above, but...
        v3fatalSrc("Recursive instantiations");
    }
}

//######################################################################
// Link state, as a visitor of each AstNode

// State to pass between config parsing and cell linking visitors.
struct LinkCellsState final {
    // Set of possible top module names from command line and configs
    std::vector<std::pair<std::string, std::string>> m_designs;
    // Default library lists to search
    std::vector<std::string> m_liblistDefault;
    // Library lists for specific cells
    std::unordered_map<std::string, std::vector<std::string>> m_liblistCell;
    // Use list for specific cells (libname, cellname)
    std::unordered_map<std::string, std::vector<std::pair<std::string, std::string>>>
        m_uselistCell;
    // Library lists for specific insts
    std::unordered_map<std::string, std::vector<std::string>> m_liblistInst;
    // Use list for specific insts (libname, cellname)
    std::unordered_map<std::string, std::vector<std::pair<std::string, std::string>>>
        m_uselistInst;
};

class LinkConfigsVisitor final : public VNVisitor {
    // STATE
    LinkCellsState& m_state;  // Context for linking cells
    bool m_isTop = false;  // Whether we're in the top-level config
    bool m_isDefault = false;  // Whether we're currently in a default clause
    string m_cell;  // Current cell being processed
    string m_hierInst;  // Current hierarchical instance being processed
    AstDot* m_dotp = nullptr;  // Current dot being processed

    // VISITORS
    void visit(AstConfig* nodep) override {
        VL_RESTORER(m_isTop);
        const auto& fullName
            = std::pair<std::string, std::string>{nodep->libname(), nodep->configname()};
        m_isTop = std::find(m_state.m_designs.begin(), m_state.m_designs.end(), fullName)
                  != m_state.m_designs.end();
        m_state.m_designs.erase(
            std::remove(m_state.m_designs.begin(), m_state.m_designs.end(), fullName),
            m_state.m_designs.end());
        iterateChildren(nodep);
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }

    void visit(AstConfigCell* nodep) override {
        if (m_isTop) m_state.m_designs.emplace_back(nodep->libname(), nodep->cellname());
    }

    void visit(AstConfigRule* nodep) override {
        if (!nodep->cellp()) {
            VL_RESTORER(m_isDefault);
            m_isDefault = true;
            iterateAndNextNull(nodep->usep());
        } else if (nodep->isCell()) {
            VL_RESTORER_CLEAR(m_cell);
            m_cell = nodep->cellp()->name();
            iterateAndNextNull(nodep->usep());
        } else {
            VL_RESTORER_COPY(m_hierInst);
            {
                VL_RESTORER(m_dotp);
                m_dotp = VN_AS(nodep->cellp(), Dot);
                iterateAndNextNull(nodep->cellp());
            }
            iterateAndNextNull(nodep->usep());
        }
    }

    void visit(AstDot* nodep) override { iterateChildren(nodep); }

    void visit(AstParseRef* nodep) override {
        if (m_isDefault) {
            m_state.m_liblistDefault.emplace_back(nodep->name());
        } else if (!m_cell.empty()) {
            m_state.m_liblistCell[m_cell].emplace_back(nodep->name());
        } else if (m_dotp) {
            m_hierInst += m_hierInst.empty() ? nodep->name() : '.' + nodep->name();
        } else if (!m_hierInst.empty()) {
            m_state.m_liblistInst[m_hierInst].emplace_back(nodep->name());
        }
    }

    void visit(AstConfigUse* nodep) override {
        if (nodep->isConfig()) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: hierarchical config rule");
        } else if (!m_cell.empty()) {
            m_state.m_uselistCell[m_cell].emplace_back(nodep->libname(), nodep->cellname());
        } else if (m_dotp) {
            m_hierInst += m_hierInst.empty() ? nodep->name() : '.' + nodep->name();
        } else if (!m_hierInst.empty()) {
            m_state.m_uselistInst[m_hierInst].emplace_back(nodep->libname(), nodep->cellname());
        }
    }

    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    LinkConfigsVisitor(AstNetlist* nodep, LinkCellsState& state)
        : m_state{state} {
        // Initialize top module from command line option
        if (!m_state.m_designs.size() && !v3Global.opt.topModule().empty()) {
            m_state.m_designs.emplace_back(v3Global.opt.work(), v3Global.opt.topModule());
        }
        iterate(nodep);
    }
};

//######################################################################
// Instances and named generate blocks declared in the scope of a module or generate block

struct LinkCellsScope final {
    // Name -> instances and generate blocks of the name, more than one only for generate
    // blocks in alternatives of generate ifs and cases (IEEE 1800-2023 27.5)
    std::unordered_map<string, std::vector<AstNode*>> m_items;
    bool m_hasUnnamed = false;  // Has generate blocks V3LinkParse names (IEEE 1800-2023 27.6)
};

// Component of the instance path of a bind, see LinkCellsVisitor::pathBindTarget
struct LinkCellsPathStep final {
    string m_name;  // Name of the instance or generate block
    string m_index;  // Index selecting an iteration of the generate loop, if any
    const AstNode* m_scopep;  // Module or generate block whose scope contains it
};
using LinkCellsPath = std::vector<LinkCellsPathStep>;

// Instance bound into an instance path, see LinkCellsVisitor::linkPathBind
struct LinkCellsPathBound final {
    string m_name;  // Name of the bound instance
    string m_modName;  // Module of the bound instance
    LinkCellsPath m_path;  // Path to the instance it is bound into
};

class LinkCellsScopeVisitor final : public VNVisitorConst {
    LinkCellsScope& m_scope;  // Scope being found
    bool m_inCond = false;  // Under a generate if or case, so not directly in the scope
    bool m_nestedOk = false;  // An if directly under is not a new scope (see V3LinkParse)

    // VISITORS
    void visit(AstCell* nodep) override {
        if (!m_inCond) m_scope.m_items[nodep->name()].push_back(nodep);
    }
    void visit(AstGenBlock* nodep) override {
        if (!nodep->name().empty()) {
            m_scope.m_items[nodep->name()].push_back(nodep);
        } else if (!nodep->genforp() && !nodep->unnamedScope()
                   && (!m_inCond
                       || (m_nestedOk && nodep->implied() && !nodep->nextp()
                           && VN_IS(nodep->itemsp(), GenIf) && !nodep->itemsp()->nextp()))) {
            iterateChildrenConst(nodep);
        } else {
            m_scope.m_hasUnnamed = true;
        }
    }
    void visit(AstGenIf* nodep) override {
        VL_RESTORER(m_inCond);
        VL_RESTORER(m_nestedOk);
        m_inCond = true;
        m_nestedOk = false;
        iterateAndNextConstNull(nodep->thensp());
        m_nestedOk = true;
        iterateAndNextConstNull(nodep->elsesp());
    }
    void visit(AstGenCase* nodep) override {
        VL_RESTORER(m_inCond);
        VL_RESTORER(m_nestedOk);
        m_inCond = true;
        m_nestedOk = true;
        for (AstGenCaseItem* const itemp : nodep->itemspList()) {
            iterateAndNextConstNull(itemp->itemsp());
        }
    }
    void visit(AstNode*) override {}  // Nothing else declares a name in this scope

    LinkCellsScopeVisitor(AstNode* stmtsp, LinkCellsScope& scope)
        : m_scope{scope} {
        iterateAndNextConstNull(stmtsp);
    }

public:
    static void apply(AstNode* stmtsp, LinkCellsScope& scope) {
        LinkCellsScopeVisitor{stmtsp, scope};
    }
};

//######################################################################

// Names a module item may create as implicit nets, for LinkCellsVisitor::hierStubItems: the
// identifiers not in a scope of its own, such as in a connection, continuous assignment or gate
// terminal, including in a generate block, for which V3LinkDot creates them in the module. Not
// in a function, process, let or class, where they are declared in that scope (IEEE 1800-2023
// 6.10), so only visible outside it by a hierarchical reference (IEEE 1800-2023 23.9), for
// which the module is kept whole anyway.
class HierStubImplicitVisitor final : public VNVisitorConst {
    const std::unordered_set<string>& m_declaredr;  // Names declared, so not implicit
    std::unordered_set<string>& m_namesr;  // Names found

    // VISITORS
    void visit(AstParseRef* nodep) override {
        // Not a name in a class or package
        const AstDot* const dotp = VN_CAST(nodep->backp(), Dot);
        if (!(dotp && dotp->colon() && dotp->rhsp() == nodep)
            && !m_declaredr.count(nodep->name())) {
            m_namesr.emplace(nodep->name());
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeProcedure* nodep) override {
        const AstAlways* const alwaysp = VN_CAST(nodep, Always);
        if (alwaysp && alwaysp->keyword() == VAlwaysKwd::CONT_ASSIGN) iterateChildrenConst(nodep);
    }
    void visit(AstNodeFTask*) override {}
    void visit(AstNodeSchema*) override {}
    void visit(AstNodeModule*) override {}
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

public:
    // CONSTRUCTORS
    HierStubImplicitVisitor(AstNode* nodep, const std::unordered_set<string>& declaredr,
                            std::unordered_set<string>& namesr)
        : m_declaredr{declaredr}
        , m_namesr{namesr} {
        iterateConst(nodep);
    }
    ~HierStubImplicitVisitor() override = default;
};

class LinkCellsVisitor final : public VNVisitor {
    // NODE STATE
    //  Entire netlist:
    //   AstNodeModule::user1p()        // V3GraphVertex*    Vertex describing this module
    //   AstNodeModule::user2p()        // AstNodeModule*    clone used for de-recursing
    //   AstCell::user1p()              // ==V3NodeModule* if done, != if unprocessed
    //   AstCell::user2()               // bool   clone renaming completed
    //  Allocated across all readFiles in V3Global::readFiles:
    //   AstNode::user4p()      // VSymEnt*    Package and typedef symbol names
    const VNUser1InUse m_inuser1;
    const VNUser2InUse m_inuser2;

    // STATE
    VInFilter* const m_filterp;  // Parser filter
    LinkCellsState& m_state;  // State for linking cells

    // Below state needs to be preserved between each module call.
    AstNodeModule* m_modp = nullptr;  // Current module
    AstPackage* m_pkgp = nullptr;  // Package being visited, which is or contains m_modp
    AstVar* m_varp = nullptr;  // Current variable
    bool m_fromBind = false;  // Visiting cells inserted by a bind directive
    bool m_inGenerate = false;  // Visiting a generate construct
    // Instance a path names -> instances bound into it
    std::unordered_map<const AstCell*, std::vector<LinkCellsPathBound>> m_pathBounds;
    // Binds to an instance path, each with the module or package containing it
    std::vector<std::pair<AstBind*, AstNodeModule*>> m_pathBinds;
    // Module or generate block -> names in its scope, for binds to an instance path
    std::unordered_map<const AstNode*, LinkCellsScope> m_scopes;
    VSymGraph m_mods;  // Symbol table of all module names
    std::unordered_map<string, AstPackage*> m_packages;  // Packages table
    std::unordered_set<string> m_autoLoaded;  // Names already searched for on disk
    LinkCellsGraph m_graph;  // Linked graph of all cell interconnects
    LibraryVertex* m_libVertexp = nullptr;  // Vertex at root of all libraries
    const V3GraphVertex* m_topVertexp = nullptr;  // Vertex of top module
    std::unordered_set<string> m_declfnWarned;  // Files we issued DECLFILENAME on
    string m_origTopModuleName;  // original name of the top module
    int m_modDepth = 0;  // Depth of the current module
    uint64_t m_statModsScanned = 0;  // Modules examined by readModNames
    // Module -> its non-parameter variables by name, found once
    std::unordered_map<const AstNodeModule*, std::unordered_map<string, const AstVar*>> m_modVars;
    uint64_t m_statModVarStmts = 0;  // Module statements examined for m_modVars
    uint64_t m_statHierStubs = 0;  // Parameterized hierarchical blocks reduced by stubHierBlocks

    // METHODS
    // Return the non-parameter variable of modp named name, if any. Found once, as this pass
    // adds no port variables to modules: bind adds cells, and the only variables it adds are
    // interface references named for an instance with a __Viftop suffix.
    const AstVar* findModVar(const AstNodeModule* modp, const string& name) {
        const auto pair = m_modVars.emplace(modp, std::unordered_map<string, const AstVar*>{});
        if (pair.second) {
            for (const AstNode* const stmtp : modp->stmtspList()) {
                ++m_statModVarStmts;
                if (const AstVar* const varp = VN_CAST(stmtp, Var)) {
                    // The first of a name, as found before
                    if (!varp->isParam()) pair.first->second.emplace(varp->name(), varp);
                }
            }
        }
        const auto it = pair.first->second.find(name);
        return it == pair.first->second.end() ? nullptr : it->second;
    }
    V3GraphVertex* vertex(AstNodeModule* nodep) {
        // Return corresponding vertex for this module
        if (!nodep->user1p()) nodep->user1p(new LinkCellsVertex{&m_graph, nodep});
        return nodep->user1u().toGraphVertex();
    }
    void newEdge(V3GraphVertex* fromp, V3GraphVertex* top, int weight, bool cuttable) {
        const V3GraphEdge* const edgep = new V3GraphEdge{&m_graph, fromp, top, weight, cuttable};
        UINFO(9, "    newEdge " << edgep << " " << fromp->name() << " -> " << top->name());
    }
    void cellEdge(V3GraphVertex* fromp, V3GraphVertex* top, int weight, bool cuttable,
                  AstCell* cellp) {
        const V3GraphEdge* const edgep
            = new CellEdge{&m_graph, fromp, top, weight, cuttable, cellp};
        UINFO(9, "    cellEdge " << edgep << " " << fromp->name() << " -> " << top->name());
    }
    void insertModInLib(const string& name, const string& libname, AstNodeModule* nodep) {
        // Be able to find the module under it's library using the name it was given
        VSymEnt* libSymp = m_mods.rootp()->findIdFlat(libname);
        if (!libSymp)
            libSymp = m_mods.rootp()->insert(libname, new VSymEnt{&m_mods, v3Global.rootp()});
        libSymp->insert(name, new VSymEnt{&m_mods, nodep});
    }
    void insertModInGlobalLib(const string& name, AstNodeModule* nodep) {
        insertModInLib(name, "__GLOBAL", nodep);
    }

    AstNodeModule* findModuleLibSym(const string& modName, const string& libname) {
        // Given module name and library name, find within that exact library
        VSymEnt* const libSymp = m_mods.rootp()->findIdFallback(libname);
        if (!libSymp) return nullptr;
        const VSymEnt* const foundp = libSymp->findIdFallback(modName);
        return foundp ? VN_AS(foundp->nodep(), NodeModule) : nullptr;
    }
    AstNodeModule* findModuleGlobalSym(const string& modName) {
        return findModuleLibSym(modName, "__GLOBAL");
    }

    AstNodeModule* findModuleSym(const string& modName, const string& libname) {
        // Given module and library to start search in, resolve using config library choices
        AstNodeModule* foundp;
        const std::string fullName = libname + "." + modName;
        // First search cell-specific use list
        const auto itCellUseList = m_state.m_uselistCell.find(fullName);
        if (itCellUseList != m_state.m_uselistCell.end()) {
            for (auto const& u : itCellUseList->second) {
                foundp = findModuleLibSym(u.second, u.first);
                if (foundp) return foundp;
            }
        }
        // Then search cell-specific library list
        const auto itCellLibList = m_state.m_liblistCell.find(fullName);
        if (itCellLibList != m_state.m_liblistCell.end()) {
            for (auto const& l : itCellLibList->second) {
                foundp = findModuleLibSym(modName, l);
                if (foundp) return foundp;
            }
        }
        // Then search IEEE config default liblist
        for (auto const& l : m_state.m_liblistDefault) {
            foundp = findModuleLibSym(modName, l);
            if (foundp) return foundp;
        }
        // Then search local library
        foundp = findModuleLibSym(modName, libname);
        if (foundp) return foundp;
        // Then search global
        foundp = findModuleGlobalSym(modName);
        return foundp;
    }

    void autoLoad(AstNode* nodep, const string& name) {
        // Read <name> from the library search path, at most once per name. Modules and
        // packages are separate name spaces, so a miss in one does not mean it was not read.
        if (!m_autoLoaded.emplace(name).second) return;
        // The parser appends, so only modules after the current last one are new
        AstNodeModule* const lastModp = VN_AS(v3Global.rootp()->modulesp()->lastp(), NodeModule);
        // If file not found, make AstNotFoundModule, rather than error out.
        // We'll throw the error when we know the module will really be needed.
        V3Parse parser{v3Global.rootp(), m_filterp};
        // true below -> other simulators treat modules in link-found files as library cells
        parser.parseFile(nodep->fileline(), AstNode::prettyName(name), true, false,
                         m_modp->libname(), "", name);
        V3Error::abortIfErrors();
        // We've read new modules, grab new pointers to their names
        readModNames(VN_AS(lastModp->nextp(), NodeModule));
    }

    AstNodeModule* resolveModule(AstNode* nodep, const string& modName, const string& libname) {
        AstNodeModule* modp = findModuleSym(modName, libname);
        if (!modp) {
            autoLoad(nodep, modName);
            // Check again
            modp = findModuleSym(modName, libname);
            if (!modp) {
                // Only reached when the file was found but declared no such module,
                // otherwise parseFile created an AstNotFoundModule for us
                nodep->v3error("Can't resolve module reference: '" << AstNode::prettyName(modName)
                                                                   << "'");
            }
        }
        return modp;
    }

    AstPackage* resolvePackage(AstNode* nodep, const string& name) {
        auto it = m_packages.find(name);
        if (it != m_packages.end()) return it->second;
        autoLoad(nodep, name);
        it = m_packages.find(name);
        return it != m_packages.end() ? it->second : nullptr;
    }

    static void removeLibFlag() {
        // If the only NodeModules are in libraries, then presumably user
        // wants to check the library, so clear library flag
        if (!v3Global.opt.topModule().empty()) return;
        for (AstNodeModule* const nodep : v3Global.rootp()->modulespList()) {
            if (!nodep->inLibrary()) return;
        }
        for (AstNodeModule* const nodep : v3Global.rootp()->modulespList()) {
            nodep->inLibrary(false);
        }
    }

    AstCell* findCellByHier(AstNetlist* nodep, const std::string& hierPath) {
        std::stringstream ss(hierPath);
        std::string top;
        bool topFound = false;
        std::getline(ss, top, '.');
        for (auto const& pair : m_state.m_designs) {
            if (top == pair.second) {
                topFound = true;
                break;
            }
        }
        if (!topFound) {
            nodep->v3error("Can't find top-level module for instance path: '" << hierPath << "'");
            V3Error::abortIfErrors();
            return nullptr;
        }

        const V3GraphVertex* vtxp = m_topVertexp;
        const CellEdge* finalEdgep = nullptr;
        std::string seg;
        while (std::getline(ss, seg, '.')) {
            finalEdgep = nullptr;
            for (const V3GraphEdge& edge : vtxp->outEdges()) {
                if (const CellEdge* const cedgep = edge.cast<CellEdge>()) {
                    if (cedgep->cellp()->name() == seg) {
                        vtxp = cedgep->top();
                        finalEdgep = cedgep;
                        break;
                    }
                }
            }
            if (!finalEdgep) return nullptr;
        }

        return finalEdgep->cellp();
    }

    // Return if an instance of the module is linked, so it is not a top module
    bool isInstantiated(AstNodeModule* modp) {
        for (const V3GraphEdge& edge : vertex(modp)->inEdges()) {
            if (edge.cast<CellEdge>()) return true;
        }
        return false;
    }
    const LinkCellsScope& scopeNames(const AstNode* ownerp, AstNode* stmtsp) {
        const auto pair = m_scopes.emplace(ownerp, LinkCellsScope{});
        if (pair.second) LinkCellsScopeVisitor::apply(stmtsp, pair.first->second);
        return pair.first->second;
    }
    // Find the instance a bind's path names, or report why not. The path starts in the scope
    // of the bind, at the module containing the bind, or at a top module. Set pathr to the
    // path from instances of the module it starts in.
    AstCell* pathBindTarget(AstBind* nodep, AstNodeModule* scopeModp, LinkCellsPath& pathr) {
        AstNode* const targetp = nodep->targetp();
        V3LinkDot::PathSegments segs;
        if (!V3LinkDot::pathSegments(targetp, segs)) {
            targetp->v3warn(E_UNSUPPORTED,
                            "Unsupported: bind target path with a range or multiple indices.");
            return nullptr;
        }
        const AstNode* ownerp = scopeModp;
        AstNode* stmtsp = scopeModp->stmtsp();
        AstCell* cellp = nullptr;
        for (size_t i = 0; i < segs.size(); ++i) {
            const string& name = segs[i].first;
            const AstNodeExpr* const indexp = segs[i].second;
            const LinkCellsScope& scope = scopeNames(ownerp, stmtsp);
            const auto it = scope.m_items.find(name);
            AstNodeModule* const rootModp = (it == scope.m_items.end() && i == 0)
                                                ? findModuleSym(name, scopeModp->libname())
                                                : nullptr;
            if (rootModp && rootModp != scopeModp && isInstantiated(rootModp)) {
                targetp->v3warn(E_UNSUPPORTED, "Unsupported: bind target path starting at a "
                                               "module that is not a top module.");
                return nullptr;
            }
            if (it == scope.m_items.end() && !rootModp) {
                if (scope.m_hasUnnamed) {
                    targetp->v3warn(E_UNSUPPORTED, "Unsupported: bind target path that may go "
                                                   "through an unnamed generate block.");
                } else {
                    targetp->v3error("Bind target path has no instance or generate block named "
                                     << AstNode::prettyNameQ(name) << ".");
                }
                return nullptr;
            }
            if (!rootModp && it->second.size() > 1) {
                targetp->v3warn(E_UNSUPPORTED, "Unsupported: bind target path through generate "
                                               "blocks with the same name "
                                                   << AstNode::prettyNameQ(name) << ".");
                return nullptr;
            }
            AstGenBlock* const blockp = rootModp ? nullptr : VN_CAST(it->second.front(), GenBlock);
            cellp = rootModp ? nullptr : VN_CAST(it->second.front(), Cell);
            const bool loop = blockp && blockp->genforp();
            if (indexp && !loop) {
                if (cellp && cellp->rangep()) {
                    targetp->v3warn(E_UNSUPPORTED, "Unsupported: bind to an arrayed instance.");
                } else {
                    targetp->v3error("Bind target path selects an index of "
                                     << AstNode::prettyNameQ(name)
                                     << ", which is not a generate loop (IEEE 1800-2023 27.4).");
                }
                return nullptr;
            }
            if (!indexp && loop) {
                targetp->v3error("Bind target path needs an index to select an iteration of "
                                 "generate loop "
                                 << AstNode::prettyNameQ(name) << " (IEEE 1800-2023 27.4).");
                return nullptr;
            }
            if (indexp && !VN_IS(indexp, Const)) {
                targetp->v3warn(E_UNSUPPORTED, "Unsupported: bind target path index that is not "
                                               "made of literals.");
                return nullptr;
            }
            if (!rootModp) {
                pathr.push_back(
                    {name, indexp ? cvtToStr(VN_AS(indexp, Const)->toSInt()) : "", ownerp});
            }
            if (rootModp) {
                ownerp = rootModp;
                stmtsp = rootModp->stmtsp();
            } else if (loop) {
                ownerp = blockp;
                stmtsp = blockp->genforp()->itemsp();
            } else if (blockp) {
                ownerp = blockp;
                stmtsp = blockp->itemsp();
            } else {
                AstNodeModule* const modp = cellp->modp();  // Null after a module error
                ownerp = modp;
                stmtsp = modp ? modp->stmtsp() : nullptr;
            }
        }
        if (!cellp) {
            targetp->v3error("Bind target path names a generate block, not an instance.");
            return nullptr;
        }
        return cellp;
    }

    // Return if the paths, from instances of the modules they start in, name the same scopes
    // before generate loops are unrolled; set sameIterations if they also select the same
    // generate loop iterations, so name the same instance
    static bool pathsOverlap(const LinkCellsPath& ap, const LinkCellsPath& bp,
                             bool& sameIterations) {
        const LinkCellsPath& shortp = ap.size() <= bp.size() ? ap : bp;
        const LinkCellsPath& longp = ap.size() <= bp.size() ? bp : ap;
        const size_t skip = longp.size() - shortp.size();
        // The longer path goes through an instance of the module the shorter one starts in,
        // directly in its scope, and on through the same scopes
        sameIterations = true;
        for (size_t i = 0; i < shortp.size(); ++i) {
            if (shortp[i].m_scopep != longp[skip + i].m_scopep) return false;
            if (shortp[i].m_name != longp[skip + i].m_name) return false;
            if (shortp[i].m_index != longp[skip + i].m_index) sameIterations = false;
        }
        return true;
    }

    // Each specialization of the module copies the generate ifs of all binds to instances of
    // it, so N binds to instances of one module make O(N^2) nodes until V3Param folds them; N
    // is the number of bind statements, so this is acceptable
    void linkPathBind(AstBind* nodep, AstNodeModule* scopeModp, size_t bindNum) {
        LinkCellsPath path;
        const AstCell* const targetCellp = pathBindTarget(nodep, scopeModp, path);
        AstNodeModule* const modp = targetCellp ? targetCellp->modp() : nullptr;
        if (!modp || modp->verilatorLib()) {
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        }
        // V3LinkDot first resolves names before generate loops are unrolled, so in all their
        // iterations, which paths from different modules may name
        std::vector<LinkCellsPathBound>& boundsr = m_pathBounds[targetCellp];
        for (AstNode* cellp = nodep->cellsp(); cellp; cellp = cellp->nextp()) {
            const AstCell* const bindCellp = VN_AS(cellp, Cell);
            // Binds into one instance are few, so search them all. Binds into the same iteration
            // of one instance are duplicates, which V3LinkDot reports once V3Param keeps them.
            for (const LinkCellsPathBound& other : boundsr) {
                bool sameIterations = false;
                if (other.m_name == bindCellp->name() && other.m_modName != bindCellp->modName()
                    && pathsOverlap(other.m_path, path, sameIterations) && !sameIterations) {
                    nodep->v3warn(E_UNSUPPORTED, "Unsupported: binds of instances named "
                                                     << bindCellp->prettyNameQ()
                                                     << " of different modules into iterations "
                                                        "of one generate loop.");
                    VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                    return;
                }
            }
            boundsr.push_back({bindCellp->name(), bindCellp->modName(), path});
        }
        // The parameter enabling the bound instances in the module
        FileLine* const flp = nodep->cellsp()->fileline();
        const string name = "__Vbind" + cvtToStr(bindNum);
        AstVar* const varp = new AstVar{flp, VVarType::GPARAM, name, VFlagBitPacked{}, 1};
        varp->ansi(true);  // Not made a localparam by a parameter port list, see V3LinkParse
        varp->isInternal(true);
        varp->valuep(new AstConst{flp, AstConst::BitFalse{}});
        modp->addStmtsp(varp);
        AstNode* const cellsp = nodep->cellsp()->unlinkFrBackWithNext();
        string names;
        for (const LinkCellsPathStep& step : path) names = VString::dot(names, ".", step.m_name);
        for (AstNode* cellp = cellsp; cellp; cellp = cellp->nextp()) {
            VN_AS(cellp, Cell)
                ->bindTarget(VN_AS(path.front().m_scopep, NodeModule)->origName(), names);
        }
        modp->addStmtsp(new AstGenIf{flp, new AstParseRef{flp, name}, cellsp, nullptr});
        {
            // Under the module containing the bind, not the target module, in the graph, as
            // the bound instances are only in the specialization of the target instance
            VL_RESTORER(m_modp);
            VL_RESTORER(m_fromBind);
            m_modp = scopeModp;
            m_fromBind = true;
            iterateAndNextNull(cellsp);
        }
        // Set it on the instance only
        FileLine* const defParamFlp = new FileLine{nodep->fileline()};
        defParamFlp->warnOff(V3ErrorCode::DEFPARAM, true);
        AstDefParam* const defParamp = new AstDefParam{
            defParamFlp, VN_AS(nodep->targetp()->unlinkFrBack(), NodeExpr),
            new AstParseRef{defParamFlp, name}, new AstConst{defParamFlp, AstConst::BitTrue{}}};
        defParamp->fromBind(true);
        nodep->replaceWith(defParamp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    void assignParamNumbers(AstPin* const firstPinp) {
        const bool firstOrdered = firstPinp && firstPinp->name() == "";
        for (AstPin* const pinp : VNList<AstPin>{firstPinp}) {
            pinp->param(true);
            const bool ordered = pinp->name() == "";
            if (ordered != firstOrdered) {
                pinp->v3warn(NONSTD, "Mixing ordered and named parameter value assignments"
                                     " (IEEE 1800-2023 23.10.2)");
            }
            if (ordered) pinp->name("__paramNumber" + cvtToStr(pinp->pinNum()));
        }
    }

    // VISITORS
    // Whether stubHierBlocks keeps a statement of a hierarchical block, as a declaration of
    // its parameters or ports, or what their declarations may use other than functions and
    // lets
    static bool hierStubKeeps(const AstNode* nodep) {
        if (const AstVar* const varp = VN_CAST(nodep, Var)) {
            return varp->isParam() || varp->isIO();
        }
        return VN_IS(nodep, Port) || VN_IS(nodep, Typedef) || VN_IS(nodep, TypedefFwd)
               || VN_IS(nodep, ParamTypeDType) || VN_IS(nodep, PackageImport)
               || VN_IS(nodep, PackageExport) || VN_IS(nodep, PackageExportStarStar)
               || VN_IS(nodep, Pragma);
    }
    // Add the names a statement kept in a stub uses, in any namespace or scope, to namesr
    static void addHierStubUses(const AstNode* itemp, std::unordered_set<string>& namesr,
                                bool& dottedr) {
        itemp->foreach([&](const AstNode* nodep) {
            if (const AstDot* const dotp = VN_CAST(nodep, Dot)) {
                if (!dotp->colon()) dottedr = true;
            } else if (!VN_IS(nodep, Const) && !nodep->name().empty()) {
                namesr.emplace(nodep->name());
            }
        });
    }
    // Add the names a statement dropped from a stub may make visible in its module to namesr:
    // those it declares, and those it may create as implicit nets, other than those in
    // declaredr. And to rangedr the names of its ranged enumeration values, before they are
    // expanded to the names with each index appended.
    static void addHierStubDrops(AstNode* itemp, const std::unordered_set<string>& declaredr,
                                 std::unordered_set<string>& namesr,
                                 std::unordered_set<string>& rangedr) {
        if (!itemp->name().empty()) namesr.emplace(itemp->name());
        // The values of an enumeration type, and the names of generate blocks
        itemp->foreach([&](const AstNode* nodep) {
            if (const AstEnumItem* const enump = VN_CAST(nodep, EnumItem)) {
                (enump->rangep() ? rangedr : namesr).emplace(enump->name());
            } else if (VN_IS(nodep, NodeGen) && !nodep->name().empty()) {
                namesr.emplace(nodep->name());
            }
        });
        HierStubImplicitVisitor{itemp, declaredr, namesr};
    }
    // Statements of blockp to keep in its stub, or none if it cannot be stubbed
    std::unordered_set<const AstNode*> hierStubItems(AstModule* blockp) {
        std::unordered_set<const AstNode*> kept;
        std::unordered_set<string> used;  // Names the kept statements use
        bool dotted = false;  // A kept statement has a hierarchical reference
        const auto keep = [&](AstNode* itemp) {
            kept.emplace(itemp);
            addHierStubUses(itemp, used, dotted);
        };
        for (AstNode* itemp = blockp->stmtsp(); itemp; itemp = itemp->nextp()) {
            if (hierStubKeeps(itemp)) keep(itemp);
        }
        // Functions and lets the kept statements use, which as used in constant expressions
        // only use other such declarations
        for (bool added = true; added;) {
            added = false;
            for (AstNode* itemp = blockp->stmtsp(); itemp; itemp = itemp->nextp()) {
                if ((VN_IS(itemp, Func) || VN_IS(itemp, Let)) && !kept.count(itemp)
                    && used.count(itemp->name())) {
                    keep(itemp);
                    added = true;
                }
            }
        }
        if (dotted) return {};
        // Do not stub if the kept statements use a name the dropped statements may declare,
        // so only legal parameters and ports are stubbed. Without regard to scopes, which
        // could hide such a use.
        std::unordered_set<string> declared;  // Names the kept statements declare
        for (const AstNode* const itemp : kept) {
            declared.emplace(itemp->name());
            // And the values of the enumeration types they declare, not in a function or let
            if (!VN_IS(itemp, NodeFTask) && !VN_IS(itemp, Let)) {
                itemp->foreach([&](const AstEnumItem* enump) { declared.emplace(enump->name()); });
            }
        }
        std::unordered_set<string> dropped;  // Names the dropped statements may declare
        std::unordered_set<string> ranged;  // Names of their ranged enumeration values
        for (AstNode* itemp = blockp->stmtsp(); itemp; itemp = itemp->nextp()) {
            if (!kept.count(itemp)) addHierStubDrops(itemp, declared, dropped, ranged);
        }
        for (const string& name : used) {
            V3Global::opCountInc();
            if (dropped.count(name)) return {};
            // Possibly a ranged enumeration value's name: its base, then a decimal index
            for (size_t pos = name.size(); pos > 1 && name[pos - 1] >= '0' && name[pos - 1] <= '9';
                 --pos) {
                V3Global::opCountInc();
                if (ranged.count(name.substr(0, pos - 1))) return {};
            }
        }
        return kept;
    }
    void stubHierBlocks(AstNetlist* netlistp) {
        // A run with hierarchical blocks uses each block's library, but V3Param only replaces
        // an instance of a parameterized block with the library for its parameters, so the
        // block's module is linked before then. Reduce the module to its parameters and ports,
        // so its instances and other contents, used by the block's own run, are not linked by
        // V3LinkDot, as for an unparameterized block, whose library replaces its module in
        // readModNames.
        if (!v3Global.opt.fHierParamStub()) return;
        const V3HierBlockOptSet& hierBlocks = v3Global.opt.hierBlocks();
        if (hierBlocks.empty()) return;
        std::unordered_set<string> paramBlocks;  // Original names of parameterized blocks
        for (const auto& pair : hierBlocks) {
            if (pair.second.mangledName() != pair.second.origName()) {
                paramBlocks.emplace(pair.second.origName());
            }
        }
        if (paramBlocks.empty()) return;
        for (AstNodeModule* modp = netlistp->modulesp(); modp;
             modp = VN_AS(modp->nextp(), NodeModule)) {
            AstModule* const blockp = VN_CAST(modp, Module);
            if (!blockp || !paramBlocks.count(blockp->origName())) continue;
            // Not this run's own block, renamed by readModNames, nor a library. A module of the
            // same name in another library is also stubbed, as V3Param also replaces it.
            if (hierBlocks.count(blockp->name())) continue;
            const std::unordered_set<const AstNode*> kept = hierStubItems(blockp);
            if (kept.empty()) continue;
            UINFO(4, "Stubbing parameterized hierarchical block " << blockp);
            ++m_statHierStubs;
            for (AstNode *itemp = blockp->stmtsp(), *nextp; itemp; itemp = nextp) {
                nextp = itemp->nextp();
                if (!kept.count(itemp)) VL_DO_DANGLING(pushDeletep(itemp->unlinkFrBack()), itemp);
            }
        }
    }

    void visit(AstNetlist* nodep) override {
        readModNames(nodep->modulesp());
        iterateChildren(nodep);

        // Replace instance module pointers based on config
        AstNodeModule* modp = nullptr;
        AstCell* cellp = nullptr;

        // Search liblists for each instance
        for (auto const& pair : m_state.m_liblistInst) {
            cellp = findCellByHier(nodep, pair.first);
            if (!cellp) continue;
            for (auto const& libname : pair.second) {
                modp = findModuleLibSym(cellp->modName(), libname);
                if (modp) {
                    cellp->modp(modp);
                    break;
                }
            }
        }

        // Search uselists for each instance
        for (auto const& pair : m_state.m_uselistInst) {
            cellp = findCellByHier(nodep, pair.first);
            for (auto const& u : pair.second) {
                modp = findModuleLibSym(u.second, u.first);
                if (modp) {
                    cellp->modp(modp);
                    break;
                }
            }
        }

        AstNode* lastModp = nodep->modulesp()->lastp();
        for (size_t i = 0; i < m_pathBinds.size(); ++i) {
            linkPathBind(m_pathBinds[i].first, m_pathBinds[i].second, i);
            // Link modules read from the library for the bound instances, maybe with more binds
            for (AstNode* modp = lastModp->nextp(); modp; modp = modp->nextp()) {
                iterate(modp);
                lastModp = modp;
            }
        }
        m_scopes.clear();

        // Find levels in graph
        m_graph.removeRedundantEdgesMax(&V3GraphEdge::followAlwaysTrue);
        if (dumpGraphLevel()) m_graph.dumpDotFilePrefixed("linkcells");
        m_graph.rank();
        for (V3GraphVertex& vtx : m_graph.vertices()) {
            if (const LinkCellsVertex* const vvertexp = vtx.cast<LinkCellsVertex>()) {
                AstNodeModule* const vmodp = vvertexp->modp();
                vmodp->level(vvertexp->rank());
            }
        }
        m_graph.rankMin();
        for (V3GraphVertex& vtx : m_graph.vertices()) {
            if (const LinkCellsVertex* const vvertexp = vtx.cast<LinkCellsVertex>()) {
                // +1 so we leave level 1 for the new wrapper we'll make in a moment
                AstNodeModule* const vmodp = vvertexp->modp();
                vmodp->depth(vvertexp->rank() + 1);
            }
        }
        if (v3Global.opt.topModule() != "" && !m_topVertexp) {
            VSpellCheck spell;
            for (V3GraphVertex& vtx : m_graph.vertices()) {
                if (const LinkCellsVertex* const vvertexp = vtx.cast<LinkCellsVertex>()) {
                    AstNodeModule* const vmodp = vvertexp->modp();
                    if (VN_IS(vmodp, Module)) spell.pushCandidate(vmodp->prettyName());
                }
            }
            const string suggest
                = spell.bestCandidateMsg(AstNode::prettyName(v3Global.opt.topModule()));
            v3error("Specified --top-module '"
                    << AstNode::prettyName(v3Global.opt.topModule())
                    << "' was not found in design.\n"
                    << (suggest.empty() ? "" : V3Error::warnMore() + suggest));
        }
        // After binds, including those in modules found by library search, added their
        // instances. The levels above were computed with the stubbed blocks' instances, so
        // modules only those instances use keep their levels, but are no longer instantiated
        // and so not linked, as for the modules under a block replaced by its library.
        stubHierBlocks(nodep);
    }
    void visit(AstNodeModule* nodep) override {
        // Module: Pick up modnames, so we can resolve cells later
        VL_RESTORER(m_modDepth);
        VL_RESTORER(m_modp);
        VL_RESTORER(m_pkgp);
        {
            // For nested modules/classes, child below parent
            if (m_modp) newEdge(vertex(m_modp), vertex(nodep), 1, false);
            m_modp = nodep;
            if (AstPackage* const pkgp = VN_CAST(nodep, Package)) m_pkgp = pkgp;
            // Need vertex to levelize even if no edges
            vertex(m_modp);
            ++m_modDepth;
            UINFO(4, "Link Module: " << nodep);
            if (nodep->fileline()->filebasenameNoExt() != nodep->prettyName()
                && !v3Global.opt.isLibraryFile(nodep->fileline()->filename(), nodep->libname())
                && !VN_IS(nodep, NotFoundModule) && !nodep->recursiveClone()
                && !nodep->isDollarUnit() && !nodep->isConstPool() && m_modDepth == 1) {
                // We only complain once per file, otherwise library-like files
                // have a huge mess of warnings
                const auto itFoundPair = m_declfnWarned.insert(nodep->fileline()->filename());
                if (itFoundPair.second) {
                    nodep->v3warn(DECLFILENAME, "Filename '"
                                                    << nodep->fileline()->filebasenameNoExt()
                                                    << "' does not match " << nodep->typeName()
                                                    << " name: " << nodep->prettyNameQ());
                }
            }
            if (VN_IS(nodep, Iface) || VN_IS(nodep, Package)) {
                nodep->inLibrary(true);  // Interfaces can't be at top, unless asked
            }

            auto const& fullName
                = std::pair<std::string, std::string>(nodep->libname(), nodep->name());
            const bool topMatch
                = std::find(m_state.m_designs.begin(), m_state.m_designs.end(), fullName)
                  != m_state.m_designs.end();
            if (topMatch) {
                m_topVertexp = vertex(nodep);
                UINFO(2, "Link --top-module: " << nodep);
                nodep->inLibrary(false);  // Safer to make sure it doesn't disappear
            }
            if (v3Global.opt.topModule().empty()
                    ? nodep->inLibrary()  // Library cells are lower
                    : !topMatch) {  // Any non-specified module is lower
                // Put under a fake vertex so that the graph ranking won't indicate
                // this is a top level module
                if (!m_libVertexp) m_libVertexp = new LibraryVertex{&m_graph};
                newEdge(m_libVertexp, vertex(nodep), 1, false);
            }
            // Note AstBind also has iteration on cells
            iterateChildren(nodep);
            nodep->checkTree();
        }
    }

    void visit(AstIfaceRefDType* nodep) override {
        // Cell: Resolve its filename.  If necessary, parse it.
        UINFO(4, "Link IfaceRef: " << nodep);
        // Use findIdUpward instead of findIdFlat; it doesn't matter for now
        // but we might support modules-under-modules someday.
        // A reference made for a cell already has the cell's module, and by name may be a
        // recursive clone not yet in the symbol table
        if (!nodep->cellp()) {
            if (AstNodeModule* const modp
                = resolveModule(nodep, nodep->ifaceName(), m_modp->libname())) {
                if (VN_IS(modp, Iface)) {
                    // Track module depths, so can sort list from parent down to children
                    if (!nodep->isVirtual()) newEdge(vertex(m_modp), vertex(modp), 1, false);
                    nodep->ifacep(VN_AS(modp, Iface));
                } else if (VN_IS(modp, NotFoundModule)) {  // Will error out later
                } else {
                    nodep->v3error("Non-interface used as an interface: "
                                   << nodep->ifaceNameQ() << "\n"
                                   << nodep->warnMore()
                                          + "... Perhaps intended an instantiation but "
                                            "are missing parenthesis (IEEE 1800-2023 23.3.2)?");
                }
            }
        }
        iterateChildren(nodep);
        assignParamNumbers(nodep->paramsp());
        // Parser didn't know what was interface, resolve now
        // For historical reasons virtual interface reference variables remain VARs
        if (m_varp && !nodep->isVirtual()) m_varp->setIfaceRef();
        // Note cannot do modport resolution here; modports are allowed underneath generates
        UINFO(4, "Link IfaceRef done: " << nodep);
    }

    void visit(AstPackageExport* nodep) override {
        // Package Export: We need to do the package before the use of a package
        iterateChildren(nodep);
        if (!nodep->packagep()) {
            nodep->packagep(resolvePackage(nodep, nodep->pkgName()));
            if (!nodep->packagep()) {
                nodep->v3error("Export package not found: " << nodep->prettyPkgNameQ());
                return;
            }
        }
        newEdge(vertex(m_modp), vertex(nodep->packagep()), 1, false);
    }
    void visit(AstPackageImport* nodep) override {
        // Package Import: We need to do the package before the use of a package
        iterateChildren(nodep);
        if (!nodep->packagep()) {
            nodep->packagep(resolvePackage(nodep, nodep->pkgName()));
            // If not found, V3LinkDot will report errors
            if (!nodep->packagep()) {
                nodep->v3error("Import package not found: " << nodep->prettyPkgNameQ());
                return;
            }
        }
        // Except within the package itself (e.g. a file included into the package imports it)
        if (nodep->packagep() != m_pkgp) {
            newEdge(vertex(m_modp), vertex(nodep->packagep()), 1, false);
        }
    }

    void visit(AstNodeGen* nodep) override {
        VL_RESTORER(m_inGenerate);
        m_inGenerate = true;
        iterateChildren(nodep);
    }
    void visit(AstBind* nodep) override {
        // Bind: Has cells underneath that need to be put into the new
        // module, and cells which need resolution
        UINFO(4, "Link Bind: " << nodep);
        AstParseRef* const targetp = VN_CAST(nodep->targetp(), ParseRef);
        if (!targetp) {
            if (m_inGenerate) {
                nodep->targetp()->v3warn(E_UNSUPPORTED, "Unsupported: bind to an instance path "
                                                        "inside a generate construct.");
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                return;
            }
            // The path may go through instances not linked yet
            m_pathBinds.emplace_back(nodep, m_modp);
            return;
        }
        const std::string name = targetp->name();

        AstNodeModule* const modp = resolveModule(nodep, name, m_modp->libname());
        if (modp && !modp->verilatorLib()) {
            AstNode* const cellsp = nodep->cellsp()->unlinkFrBackWithNext();
            // Module may have already linked, so need to pick up these new cells
            VL_RESTORER(m_modp);
            VL_RESTORER(m_fromBind);
            m_modp = modp;
            m_fromBind = true;
            // Important that this adds to end, as next iterate assumes does all cells
            modp->addStmtsp(cellsp);
            iterateAndNextNull(cellsp);
        }
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }

    void checkGateNotInIface(const AstNode* nodep) {
        if (VN_IS(m_modp, Iface)) {
            nodep->v3error("Interface " << m_modp->prettyNameQ()
                                        << " cannot instantiate a gate primitive"
                                           " (IEEE 1800-2023 25.3)");
        }
    }
    // AstImplicit and AstPull are only created by gate primitive instances
    void visit(AstImplicit* nodep) override { checkGateNotInIface(nodep); }
    void visit(AstPull* nodep) override { checkGateNotInIface(nodep); }

    void visit(AstCell* nodep) override {
        // Cell: Resolve its filename.  If necessary, parse it.
        // Execute only once.  Complication is that cloning may result in
        // user1 being set (for pre-clone) so check if user1() matches the
        // m_mod, if 0 never did it, if !=, it is an unprocessed clone
        const bool cloned = (nodep->user1p() && nodep->user1p() != m_modp);
        if (nodep->user1p() == m_modp) return;  // AstBind and AstNodeModule may call a cell twice
        if (nodep->modName() == m_origTopModuleName) {
            if (v3Global.opt.hierChild() && nodep->modName() == m_modp->origName()) {
                // Only the root of the recursive instantiation can be a hierarchical block.
                nodep->modName(m_modp->name());
            } else {
                // non-top module will be the top module of this run
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                return;
            }
        }
        nodep->user1p(m_modp);
        // Only set, as recursive module clones are revisited outside the bind
        if (m_fromBind) nodep->fromBind(true);
        //
        if (!nodep->modp() || cloned) {
            UINFO(4, "Link Cell: " << nodep);
            // Use findIdFallback instead of findIdFlat; it doesn't matter for now
            // but we might support modules-under-modules someday.
            AstNodeModule* cellmodp = resolveModule(nodep, nodep->modName(), m_modp->libname());
            // The library model is not saved, and a restored handle to it would be stale
            if (cellmodp && cellmodp->verilatorLib() && v3Global.opt.savable()) {
                nodep->v3warn(E_UNSUPPORTED, "Unsupported: --savable with --lib-create library "
                                                 + cellmodp->prettyNameQ());
            }
            if (cellmodp) {
                if (nodep->hasDriveStrength()) {
                    if (VN_IS(cellmodp, Primitive)) {
                        nodep->v3warn(E_UNSUPPORTED,
                                      "Unsupported: drive strength on UDP instance");
                    } else {
                        nodep->v3error("Drive strength is only allowed on UDP instances, not on "
                                       "an instance of "
                                       << cellmodp->verilogKwd() << " " << cellmodp->prettyNameQ()
                                       << " (IEEE 1800-2023 23.3.2)");
                    }
                }
                if (cellmodp == m_modp || cellmodp->user2p() == m_modp) {
                    UINFO(1, "Self-recursive module " << cellmodp);
                    cellmodp->recursive(true);
                    nodep->recursive(true);
                    if (!cellmodp->recursiveClone()) {
                        // In the non-Vrcm, which needs to point to Vrcm flavor
                        //
                        // Make a clone which this cell points to
                        // Later, the clone's cells will also point clone'd name
                        // This lets us link the XREFs between the (uncloned) children so
                        // they don't point to the same module which would
                        // break parameter resolution.
                        AstNodeModule* otherModp = VN_CAST(cellmodp->user2p(), NodeModule);
                        if (!otherModp) {
                            otherModp = cellmodp->cloneTree(false);
                            otherModp->name(otherModp->name() + "__Vrcm");
                            otherModp->user1p(nullptr);  // Need new vertex
                            otherModp->user2p(cellmodp);
                            otherModp->recursiveClone(true);
                            // user1 etc will retain its pre-clone value
                            cellmodp->user2p(otherModp);
                            v3Global.rootp()->addModulesp(otherModp);
                            newEdge(vertex(cellmodp), vertex(otherModp), 1, false);
                        }
                        cellmodp = otherModp;
                        nodep->modp(cellmodp);
                    } else {
                        // In the Vrcm, which needs to point back to Vrcm flavor
                        // The cell already has the correct resolution (to Vrcm)
                        nodep->modp(cellmodp);
                        // We don't create a V3GraphEdge (as it would be circular)
                    }
                } else {  // Non-recursive
                    // Track module depths, so can sort list from parent down to children
                    nodep->modp(cellmodp);
                    cellEdge(vertex(m_modp), vertex(cellmodp), 1, false, nodep);
                }
            }
        }
        // Bind may add a module instance to an interface; the interface itself may not
        const AstModule* const cellModulep = VN_CAST(nodep->modp(), Module);
        if (VN_IS(m_modp, Iface) && !m_fromBind
            && (VN_IS(nodep->modp(), Primitive)
                || (cellModulep && !cellModulep->isChecker() && !cellModulep->isProgram()))) {
            nodep->v3error("Interface " << m_modp->prettyNameQ() << " cannot instantiate "
                                        << nodep->modp()->verilogKwd() << " "
                                        << nodep->modp()->prettyNameQ()
                                        << " (IEEE 1800-2023 25.3)");
        }
        // A checker body can instantiate only checkers (IEEE 1800-2023 17.2)
        const AstModule* const parentModp = VN_CAST(m_modp, Module);
        const AstModule* const cellModp = VN_CAST(nodep->modp(), Module);
        if (parentModp && parentModp->isChecker() && nodep->modp()
            && !(cellModp && cellModp->isChecker())) {
            nodep->v3error("Instance of " << nodep->modp()->verilogKwd() << " "
                                          << nodep->modp()->prettyNameQ()
                                          << " in a checker, which can instantiate only checkers"
                                             " (IEEE 1800-2023 17.2).");
        }
        // Remove AstCell(AstPin("",nullptr)), it's a side effect of how we parse "()"
        // the empty middle is identical to the empty rule that must find pins in "(,)".
        if (nodep->pinsp() && !nodep->pinsp()->nextp() && nodep->pinsp()->name() == ""
            && !nodep->pinsp()->exprp()) {
            pushDeletep(nodep->pinsp()->unlinkFrBackWithNext());
        }
        if (nodep->paramsp() && !nodep->paramsp()->nextp() && nodep->paramsp()->name() == ""
            && !nodep->paramsp()->exprp()) {
            pushDeletep(nodep->paramsp()->unlinkFrBackWithNext());
        }
        // Convert .* to list of pins
        FileLine* pinStarFlp = nullptr;
        bool pinDotName = false;
        for (AstPin* const pinp : nodep->pinspList()) {
            if (pinp->svDotName()) pinDotName = true;
            if (pinp->dotStar()) {
                if (pinStarFlp)
                    pinp->v3error("Duplicate .* in an instance (IEEE 1800-2023 23.3.2)");
                pinStarFlp = pinp->fileline();
                // Done with this fake pin
                VL_DO_DANGLING(pinp->unlinkFrBack()->deleteTree(), pinp);
            }
        }
        // Convert unnamed pins to pin number based assignments
        for (AstPin* const pinp : nodep->pinspList()) {
            if (pinp->name() == "") pinp->name("__pinNumber" + cvtToStr(pinp->pinNum()));
        }
        assignParamNumbers(nodep->paramsp());
        if (nodep->modp()) {
            nodep->modName(nodep->modp()->name());
            if (VN_IS(nodep->modp(), Primitive) && (pinStarFlp || pinDotName)) {
                nodep->v3error("UDP instance ports must be connected by position, not by name"
                               " (IEEE 1800-2023 29.8)");
            }
            // Note what pins exist
            std::unordered_set<string> ports;  // Symbol table of all connected port names
            for (AstPin* const pinp : nodep->pinspList()) {
                if ((pinStarFlp || pinDotName) && pinp->name().substr(0, 11) == "__pinNumber") {
                    pinp->v3error("Mixing positional and .*/named instantiation connection"
                                  " (IEEE 1800-2023 23.3.2)");
                }
                if (pinp->eventExpr()) {
                    // Only a checker port may be connected to an event expression
                    // (IEEE 1800-2023 17.3, 23.3.2)
                    const AstModule* const modp = VN_CAST(nodep->modp(), Module);
                    if (modp && modp->isChecker()) {
                        pinp->v3warn(E_UNSUPPORTED, "Unsupported: event expression as an"
                                                    " instance port connection"
                                                    " (IEEE 1800-2023 17.3).");
                    } else {
                        pinp->v3error("Event expression is not a legal port connection of a"
                                      " module instance (IEEE 1800-2023 23.3.2).");
                    }
                } else if (!pinp->exprp()) {
                    if (pinp->name().substr(0, 11) == "__pinNumber") {
                        pinp->v3warn(PINNOCONNECT,
                                     "Instance pin is not connected: " << pinp->prettyNameQ());
                    } else {
                        pinp->v3warn(PINCONNECTEMPTY,
                                     "Instance pin connected by name with empty reference: "
                                         << pinp->prettyNameQ());
                    }
                }
                ports.insert(pinp->name());
            }
            // We search ports, rather than in/out declarations as they aren't resolved yet,
            // and it's easier to do it now than in V3LinkDot when we'd need to repeat steps.
            for (AstNode* const portnodep : nodep->modp()->stmtspList()) {
                if (const AstPort* const portp = VN_CAST(portnodep, Port)) {

                    if (ports.find(portp->name()) == ports.end()
                        && ports.find("__pinNumber" + cvtToStr(portp->pinNum())) == ports.end()) {
                        if (pinStarFlp) {
                            UINFO(9, "    need .* PORT  " << portp);
                            // Create any not already connected
                            AstPin* const newp = new AstPin{
                                pinStarFlp, 0, portp->name(),
                                new AstParseRef{pinStarFlp, portp->name(), nullptr, nullptr}};
                            newp->svDotName(true);
                            newp->svImplicit(true);
                            nodep->addPinsp(newp);
                        } else {  // warn on the CELL that needs it, not the port

                            // We *might* not want to warn on this port, if it happened to be
                            // an input with a default value in the module declaration. Our
                            // AstPort* (portp) doesn't have that information, but the Module
                            // (nodep->modp()) statements do that have information in an AstVar*
                            // with the same name() as the port. We'll look for that in-line here,
                            // if a port is missing on this instance.

                            // Get the AstVar for this AstPort, if it exists
                            const AstVar* const portp_varp
                                = findModVar(nodep->modp(), portp->name());

                            // Is the matching Module port: an INPUT, with default value (in
                            // valuep):
                            if (portp_varp && portp_varp->isInput() && portp_varp->valuep()) {
                                // Do not warn
                                // Create b/c not already connected, and it does exist.
                                AstPin* const newp
                                    = new AstPin{nodep->fileline(), 0, portp->name(), nullptr};
                                nodep->addPinsp(newp);
                            } else {
                                // Not forming the source contexts of a warning that is off
                                if (!nodep->fileline()->warnIsOff(V3ErrorCode::PINMISSING)) {
                                    nodep->v3warn(PINMISSING,
                                                  "Instance has missing pin: "
                                                      << portp->prettyNameQ() << '\n'
                                                      << nodep->warnContextPrimary() << '\n'
                                                      << portp->warnOther()
                                                      << "... Location of port declaration\n"
                                                      << portp->warnContextSecondary());
                                }
                                AstPin* const newp
                                    = new AstPin{nodep->fileline(), 0, portp->name(), nullptr};
                                nodep->addPinsp(newp);
                            }
                        }
                    }
                }
            }
        }
        if (VN_IS(nodep->modp(), Iface)) {
            // Cell really is the parent's instantiation of an interface, not a normal module
            // Make sure we have a variable to refer to this cell, so can <ifacename>.<innermember>
            // in the same way that a child does.  Rename though to avoid conflict with cell.
            // This is quite similar to how classes work; when unpacked
            // classes are better supported may remap interfaces to be more
            // like a class.
            if (!nodep->hasIfaceVar()) {
                const string varName
                    = nodep->name() + "__Viftop";  // V3LinkDot looks for this naming
                AstIfaceRefDType* const idtypep = new AstIfaceRefDType{
                    nodep->fileline(), nodep->name(), nodep->modp()->name()};
                idtypep->ifacep(nullptr);  // cellp overrides
                idtypep->cellp(nodep);  // Only set when real parent cell known.
                AstVar* varp;
                if (nodep->rangep()) {
                    // Multi-dim arrays wrap one UnpackArrayDType per range, innermost first.
                    std::vector<AstRange*> rangesp;
                    for (AstRange* const rp : nodep->rangepList()) rangesp.push_back(rp);
                    AstNodeDType* dtp = idtypep;
                    for (auto it = rangesp.rbegin(); it != rangesp.rend(); ++it) {
                        dtp = new AstUnpackArrayDType{nodep->fileline(), VFlagChildDType{}, dtp,
                                                      (*it)->cloneTree(false)};
                    }
                    varp = new AstVar{nodep->fileline(), VVarType::IFACEREF, varName,
                                      VFlagChildDType{}, dtp};
                } else {
                    varp = new AstVar{nodep->fileline(), VVarType::IFACEREF, varName,
                                      VFlagChildDType{}, idtypep};
                }
                varp->isIfaceParent(true);
                nodep->addNextHere(varp);
                nodep->hasIfaceVar(true);
            }
        }
        if (nodep->modp()) {  //
            iterateChildren(nodep);
        }
        UINFO(4, " Link Cell done: " << nodep);
    }

    void visit(AstRefDType* nodep) override {
        iterateChildren(nodep);
        assignParamNumbers(nodep->paramsp());
        if (m_varp) {  // Parser didn't know what was interface, resolve now
            AstNodeModule* const varModp = findModuleSym(nodep->name(), m_modp->libname());
            if (AstIface* const ifacep = VN_CAST(varModp, Iface)) {
                // Might be an interface, but might also not really be due to interface being
                // hidden by another declaration.  Assume it is relevant and order as-if.
                // This is safe because an interface cannot instantiate a module, so false
                // module->interface edges are harmless.
                newEdge(vertex(m_modp), vertex(ifacep), 1, false);
            }
        }
    }
    void visit(AstClassOrPackageRef* nodep) override {
        iterateChildren(nodep);
        assignParamNumbers(nodep->paramsp());
        // Inside a class, an extends or reference to another class
        // Note we don't add a V3GraphEdge{vertex(m_modp), vertex(nodep->classOrPackagep()}
        // We could for an extends, but for another reference we cannot, as
        // it is legal to have classes both with parameters that link to each other
    }

    void visit(AstVar* nodep) override {
        {
            VL_RESTORER(m_varp);
            m_varp = nodep;
            iterateAndNextNull(nodep->childDTypep());
        }
        iterateAndNextNull(nodep->delayp());
        iterateAndNextNull(nodep->valuep());
        iterateAndNextNull(nodep->attrsp());
    }

    void visit(AstNode* nodep) override { iterateChildren(nodep); }

    // METHODS
    static void warnModDup(AstNodeModule* nodep, const AstNodeModule* firstp) {
        // Report nodep as a duplicate of firstp; caller deletes nodep
        if (firstp->fileline()->warnIsOff(V3ErrorCode::MODDUP)
            || nodep->fileline()->warnIsOff(V3ErrorCode::MODDUP)) {
            return;
        }
        nodep->v3warn(MODDUP, "Duplicate declaration of "
                                  << nodep->verilogKwd() << ": " << nodep->prettyNameQ() << '\n'
                                  << nodep->warnContextPrimary() << '\n'
                                  << firstp->warnOther()
                                  << "... Location of original declaration\n"
                                  << firstp->warnContextSecondary());
    }
    static void renamePackageFromModule(AstPackage* pkgp) {
        // A module and a package may share a name (IEEE 1800-2023 3.13), but their
        // generated C++ classes may not. ...__Vpkg is stripped by prettyName.
        if (pkgp->name() != pkgp->origName()) return;  // Already renamed
        pkgp->name(pkgp->origName() + "__Vpkg");
        UINFO(9, "Package rename as module has same name " << pkgp);
    }
    void readModNames(AstNodeModule* firstp) {
        // mangled_name, BlockOptions
        const V3HierBlockOptSet& hierBlocks = v3Global.opt.hierBlocks();
        const auto hierIt = vlstd::as_const(hierBlocks).find(v3Global.opt.topModule());
        UASSERT((hierIt != hierBlocks.end()) == !!v3Global.opt.hierChild(),
                "information of the top module must exist if --hierarchical-child is set");
        // Look at the new modules, and store pointers to their names
        for (AstNodeModule* const nodep : VNList<AstNodeModule>{firstp}) {
            ++m_statModsScanned;
            if (AstPackage* const pkgp = VN_CAST(nodep, Package)) {
                // Packages have their own global name space (IEEE 1800-2023 3.13)
                const auto result = m_packages.emplace(pkgp->origName(), pkgp);
                if (result.second) {
                    V3Control::applyModule(pkgp);
                    if (findModuleGlobalSym(pkgp->origName())) renamePackageFromModule(pkgp);
                } else if (result.first->second != pkgp) {
                    warnModDup(pkgp, result.first->second);
                    pkgp->unlinkFrBack();
                    VL_DO_DANGLING(pushDeletep(pkgp), pkgp);
                }
                continue;
            }
            if (v3Global.opt.hierChild() && nodep->origName() == hierIt->second.origName()) {
                nodep->name(hierIt->first);  // Change name of this module to be mangled name
                                             // considering parameter
            }
            const AstNodeModule* const libFoundp
                = findModuleLibSym(nodep->origName(), nodep->libname());
            const AstNodeModule* const globalFoundp = findModuleGlobalSym(nodep->name());
            if (libFoundp && libFoundp == nodep) {
                // Ok
            } else if (libFoundp && !globalFoundp) {
                // Clones are locally made and don't need to user-resolve globally
                UASSERT_OBJ(nodep->recursiveClone(), nodep,
                            "Module should be found globally if inserted in lib");
            } else if (libFoundp) {
                if (hierBlocks.find(nodep->name()) == hierBlocks.end()) {
                    warnModDup(nodep, libFoundp);
                }
                nodep->unlinkFrBack();
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
            } else if (globalFoundp && globalFoundp != nodep) {
                // ...__LIB__ stripped by prettyName
                const string newName = nodep->libname() + "__LIB__" + nodep->origName();
                UINFO(9, "Module rename as in multiple libraries " << newName << " <- " << nodep);
                insertModInLib(nodep->origName(), nodep->libname(), nodep);  // Original name
                nodep->name(newName);
                insertModInGlobalLib(nodep->name(), nodep);
                V3Control::applyModule(nodep);
            } else {
                insertModInLib(nodep->origName(), nodep->libname(), nodep);
                insertModInGlobalLib(nodep->name(), nodep);
                V3Control::applyModule(nodep);
                // Resolve package/module name collisions, whichever was declared first
                const auto pkgIt = m_packages.find(nodep->name());
                if (pkgIt != m_packages.end()) renamePackageFromModule(pkgIt->second);
            }
        }
        // if (debug() >= 9) m_mods.dump(cout, "-syms: ");
    }

public:
    // CONSTRUCTORS
    LinkCellsVisitor(AstNetlist* nodep, VInFilter* filterp, LinkCellsState& state)
        : m_filterp{filterp}
        , m_state{state}
        , m_mods{nodep} {
        if (v3Global.opt.hierChild()) {
            const V3HierBlockOptSet& hierBlocks = v3Global.opt.hierBlocks();
            UASSERT(!v3Global.opt.topModule().empty(),
                    "top module must be explicitly specified in hierarchical mode");
            const V3HierBlockOptSet::const_iterator hierIt
                = hierBlocks.find(v3Global.opt.topModule());
            UASSERT(hierIt != hierBlocks.end(),
                    "top module must be listed in --hierarchical-block");
            m_origTopModuleName = hierIt->second.origName();
        } else {
            m_origTopModuleName = v3Global.opt.topModule();
        }
        removeLibFlag();
        iterate(nodep);
    }
    ~LinkCellsVisitor() override {
        V3Stats::addStat("LinkCells, Modules scanned", m_statModsScanned);
        V3Stats::addStat("LinkCells, Module statements scanned for variables", m_statModVarStmts);
        V3Stats::addStat("LinkCells, Hierarchical blocks stubbed", m_statHierStubs);
        if (debug() >= 5 || dumpGraphLevel() >= 5) { m_mods.dumpFilePrefixed("linkcells"); }
    }
};

//######################################################################
// Link class functions

void V3LinkCells::link(AstNetlist* nodep, VInFilter* filterp) {
    UINFO(4, __FUNCTION__ << ": ");
    // Configs must be parsed first because they determine the library search order for linking
    LinkCellsState state;
    { LinkConfigsVisitor{nodep, state}; }
    { LinkCellsVisitor{nodep, filterp, state}; }
}
