// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Replicate modules for parameterization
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
// PARAM TRANSFORMATIONS:
//   Top down traversal:
//      For each cell:
//          If parameterized,
//              Determine all parameter widths, constant values.
//              (Interfaces also matter, as if a module is parameterized
//              this effectively changes the width behavior of all that
//              reference the iface.)
//
//              Clone module cell calls, renaming with __{par1}_{par2}_...
//              Substitute constants for cell's module's parameters.
//              Relink pins and cell and ifacerefdtype to point to new module.
//
//              For interface Parent's we have the AstIfaceRefDType::cellp()
//              pointing to this module.  If that parent cell's interface
//              module gets parameterized, AstIfaceRefDType::cloneRelink
//              will update AstIfaceRefDType::cellp(), and V3LinkDot will
//              see the new interface.
//
//              However if a submodule's AstIfaceRefDType::ifacep() points
//              to the old (unparameterized) interface and needs correction.
//              To detect this we must walk all pins looking for interfaces
//              that the parent has changed and propagate down.
//
//          Then process all modules called by that cell.
//          (Cells never referenced after parameters expanded must be ignored.)
//
//      An interface port actual that is a hierarchical reference to an instance below the
//      module, e.g. '.bus(h.b)', is resolved by specializing copies of the instances on its
//      path in their containers, as the instances themselves are specialized only after
//      the module's cells. These copies are cloned cells, deleted after, and give the modules
//      the instances get in their own turn. A copy is not specialized where that could
//      change other modules, e.g. with parameters referring to an instance not specialized
//      yet; the actual is then resolved as before.
//
//      Arrayed instances of modules and interfaces are expanded into their
//      elements before the above, each element knowing its position in the
//      array (for V3Width to select its part of the port connections).
//      Interface array ports are split into a variable for each element.
//
//   After we complete parameters, the varp's will be wrong (point to old module)
//   and must be relinked.
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Param.h"

#include "V3Case.h"
#include "V3Const.h"
#include "V3EmitV.h"
#include "V3HierBlock.h"
#include "V3LinkDot.h"
#include "V3LinkDotIfaceCapture.h"
#include "V3MemberMap.h"
#include "V3Os.h"
#include "V3Parse.h"
#include "V3Simulate.h"
#include "V3Stats.h"
#include "V3Unroll.h"
#include "V3Width.h"

#include <cctype>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <map>
#include <memory>
#include <set>
#include <unordered_map>
#include <vector>

VL_DEFINE_DEBUG_FUNCTIONS;

static void cleanTwoStateParamValue(AstVar* varp) {
    if (AstNodeExpr* const valuep = VN_CAST(varp->valuep(), NodeExpr)) {
        if (varp->dtypep() || VN_IS(valuep, ConsStruct)) {
            SimulateVisitor::cleanTwoStateValue(valuep, varp->dtypep());
        }
    }
}

// Walk a class-typed node through typedef/RefDType chains to its ClassRefDType, or null.
static AstClassRefDType* classRefDTypeOfNode(AstNode* nodep) {
    while (AstTypedef* const tdp = VN_CAST(nodep, Typedef)) nodep = tdp->subDTypep();
    AstNodeDType* const dtp = VN_CAST(nodep, NodeDType);
    return dtp ? VN_CAST(dtp->skipRefOrNullp(), ClassRefDType) : nullptr;
}

// Name of a generate block as V3LinkDot writes it in a defparam path: as declared, so an
// escaped name containing '.' is one component, with the index of a loop iteration in brackets
static string defparamBlockName(const string& name) {
    const size_t braPos = name.find("__BRA__");
    if (braPos == string::npos) return name;
    string index = name.substr(braPos + 7, name.size() - braPos - 14);
    if (VString::startsWith(index, "__02D")) index = "-" + index.substr(5);  // See encodeNumber
    return name.substr(0, braPos) + "[" + index + "]";
}

// Instance path without the empty names of unnamed generate blocks, as V3LinkDot has no scope
// for them
static string defparamPath(const string& path) {
    string result;
    for (const string& name : VString::split(path, '.')) result = VString::dot(result, ".", name);
    return result;
}

//######################################################################
// Hierarchical block and parameter db (modules without parameters are also handled)

class ParameterizedHierBlocks final {
    using HierBlockOptsByOrigName = std::multimap<std::string, const V3HierarchicalBlockOption*>;
    using HierMapIt = HierBlockOptsByOrigName::const_iterator;
    using HierBlockModMap = std::map<const std::string, AstNodeModule*>;
    using ParamConstMap = std::map<const std::string, std::unique_ptr<AstConst>>;
    using GParamsMap = std::map<const std::string, AstVar*>;  // key:parameter name value:parameter

    // MEMBERS
    const bool m_hierSubRun;  // Is in sub-run for hierarchical verilation
    // key:Original module name, value:HiearchyBlockOption*
    // If a module is parameterized, the module is uniquified to overridden parameters.
    // This is why HierBlockOptsByOrigName is multimap.
    HierBlockOptsByOrigName m_hierBlockOptsByOrigName;
    // key:mangled module name, value:AstNodeModule*
    HierBlockModMap m_hierBlockMod;
    // Overridden parameters of the hierarchical block
    std::map<const V3HierarchicalBlockOption*, ParamConstMap> m_hierParams;
    // Parameter variables of hierarchical blocks
    std::map<const std::string, GParamsMap> m_modParams;
    // Formals declared without a type, whose type is that of the assigned value
    std::set<const AstVar*> m_untypedParams;

    // METHODS

public:
    ParameterizedHierBlocks(const V3HierBlockOptSet& hierOpts, AstNetlist* nodep)
        // A type parameter file only describes a child's own types; the final consolidation
        // run has none, but must still substitute the libraries it consumes.
        : m_hierSubRun{!v3Global.opt.hierBlocks().empty() || v3Global.opt.hierChild()} {
        for (const auto& hierOpt : hierOpts) {
            m_hierBlockOptsByOrigName.emplace(hierOpt.second.origName(), &hierOpt.second);
            const V3HierarchicalBlockOption::ParamStrMap& params = hierOpt.second.params();
            ParamConstMap& consts = m_hierParams[&hierOpt.second];
            for (const auto& pItr : params) {
                std::unique_ptr<AstConst> constp{AstConst::parseParamLiteral(
                    new FileLine{FileLine::builtInFilename()}, pItr.second)};
                UASSERT(constp, pItr.second << " is not a valid parameter literal");
                const bool inserted = consts.emplace(pItr.first, std::move(constp)).second;
                UASSERT(inserted, pItr.first << " is already added");
            }
            // origName may be already registered, but it's fine.
            m_modParams.insert({hierOpt.second.origName(), {}});
        }
        for (AstNodeModule* const modp : nodep->modulespList()) {
            if (hierOpts.find(modp->name()) != hierOpts.end()) {
                m_hierBlockMod.emplace(modp->name(), modp);
            }
            // Recursive hierarchical module may change its name, so we have to match its origName.
            // Collect values from recursive cloned module as parameters in the top module could be
            // overridden.
            const string actualModName = modp->recursiveClone() ? modp->origName() : modp->name();
            const auto defParamIt = m_modParams.find(actualModName);
            if (defParamIt != m_modParams.end()) {
                // modp is the original of parameterized hierarchical block
                for (AstNode* const stmtp : modp->stmtspList()) {
                    if (AstVar* const varp = VN_CAST(stmtp, Var)) {
                        if (varp->isGParam()) defParamIt->second.emplace(varp->name(), varp);
                        // Recorded before V3Param resolves the type from the assigned value.
                        const AstBasicDType* const dtypep
                            = VN_CAST(varp->childDTypep(), BasicDType);
                        if (varp->isGParam() && dtypep && dtypep->implicit()) {
                            m_untypedParams.emplace(varp);
                        }
                    }
                }
            }
        }
    }
    bool hierSubRun() const { return m_hierSubRun; }
    bool isHierBlock(const string& origName) const {
        return m_hierBlockOptsByOrigName.find(origName) != m_hierBlockOptsByOrigName.end();
    }
    AstNodeModule* findByParams(const string& origName, AstPin* firstPinp,
                                const AstNodeModule* modp) {
        UASSERT(isHierBlock(origName), origName << " is not hierarchical block");
        // This module is a hierarchical block. Need to replace it by the --lib-create wrapper.
        const std::pair<HierMapIt, HierMapIt> candidates
            = m_hierBlockOptsByOrigName.equal_range(origName);
        const auto paramsIt = m_modParams.find(origName);
        UASSERT_OBJ(paramsIt != m_modParams.end(), modp, origName << " must be registered");
        HierMapIt hierIt;
        for (hierIt = candidates.first; hierIt != candidates.second; ++hierIt) {
            bool found = true;
            size_t paramIdx = 0;
            const ParamConstMap& params = m_hierParams[hierIt->second];
            UASSERT(params.size() == hierIt->second->params().size(), "not match");
            for (AstPin* const pinp : VNList<AstPin>{firstPinp}) {
                if (!pinp->exprp()) continue;
                if (const AstVar* const modvarp = pinp->modVarp()) {
                    AstConst* const constp = VN_AS(pinp->exprp(), Const);
                    UASSERT_OBJ(constp, pinp,
                                "parameter for a hierarchical block must have been constified");
                    const auto paramIt = paramsIt->second.find(modvarp->name());
                    UASSERT_OBJ(paramIt != paramsIt->second.end(), modvarp, "must be registered");
                    // An untyped parameter takes the type of its value
                    const bool untyped = m_untypedParams.count(paramIt->second);
                    AstConst* const defValuep = VN_CAST(paramIt->second->valuep(), Const);
                    if (defValuep && areSame(constp, defValuep)
                        && (!untyped || constp->sameValueType(defValuep))) {
                        UINFO(5, "Setting default value of " << constp << " to " << modvarp);
                        continue;  // Skip this parameter because setting the same value
                    }
                    const auto pIt = vlstd::as_const(params).find(modvarp->name());
                    UINFO(5, "Comparing " << modvarp->name() << " " << constp);
                    if (pIt == params.end() || paramIdx >= params.size()
                        || !areSame(constp, pIt->second.get())) {
                        found = false;
                        break;
                    }
                    if (untyped && !constp->sameValueType(pIt->second.get())) {
                        found = false;
                        break;
                    }
                    UINFO(5, "Matched " << modvarp->name() << " " << constp << " and "
                                        << pIt->second.get());
                    ++paramIdx;
                }
            }
            if (found && paramIdx == hierIt->second->params().size()) break;
        }
        UASSERT_OBJ(hierIt != candidates.second, firstPinp, "No --lib-create wrapper found");
        // parameter settings will be removed in the bottom of caller visitCell().
        const HierBlockModMap::const_iterator modIt
            = m_hierBlockMod.find(hierIt->second->mangledName());
        UASSERT_OBJ(modIt != m_hierBlockMod.end(), firstPinp,
                    hierIt->second->mangledName() << " is not found");

        return modIt->second;
    }
    static bool areSame(AstConst* pinValuep, AstConst* hierOptParamp) {
        if (pinValuep->isString()) {
            return pinValuep->num().toString() == hierOptParamp->num().toString();
        }

        if (hierOptParamp->isDouble()) {
            double var;
            if (pinValuep->isDouble()) {
                var = pinValuep->num().toDouble();
            } else {  // Cast from integer to real
                V3Number varNum{pinValuep, V3Number::Double{}, 0.0};
                varNum.opIToRD(pinValuep->num());
                var = varNum.toDouble();
            }
            // Exact, as a different value is a different parameter value; hierarchical block
            // values are passed as hexadecimal floating point, so are exact too
            return var == hierOptParamp->num().toDouble();
        }
        // Now integer type is assumed
        // Bitwidth of hierOptParamp is accurate because V3Width already calculated in the
        // previous run. Bitwidth of pinValuep is before width analysis, so pinValuep is casted
        // to hierOptParamp width.
        V3Number varNum{pinValuep, hierOptParamp->num().width()};
        if (pinValuep->isDouble()) {  // Need to cast to int
            // Parameter is actually an integral type, but passed value is floating point.
            // Conversion from real to integer uses rounding in V3Width.cpp
            varNum.opRToIRoundS(pinValuep->num());
        } else if (pinValuep->isSigned()) {
            varNum.opExtendS(pinValuep->num(), pinValuep->num().width());
        } else {
            varNum.opAssign(pinValuep->num());
        }
        return varNum.isCaseEq(hierOptParamp->num());
    }
};

// A pin through a generate block, unlinked before V3Param elaborates it (see ParamTop)
static AstVarXRef* unlinkedGenBlockPinRef(AstNode* exprp) {
    while (const AstNodePreSel* const selp = VN_CAST(exprp, NodePreSel)) exprp = selp->fromp();
    AstVarXRef* const xrefp = VN_CAST(exprp, VarXRef);
    return xrefp && !xrefp->varp() && xrefp->containsGenBlock() ? xrefp : nullptr;
}

//######################################################################
// Remove parameters from cells and build new modules

// True if every use of this definition elaborates a clone, leaving it a template.
static bool elaboratesOnClones(const AstNodeModule* modp) {
    if (const AstClass* const classp = VN_CAST(modp, Class)) return classp->hasGParam();
    return VN_IS(modp, Module) || VN_IS(modp, Iface);
}

// The same-named member of the default clone of the class template declaring memberp
template <typename T>
static T* defaultCloneMember(VMemberMap& memberMap, const T* memberp) {
    const AstClass* const templatep = AstNode::cast<AstClass>(memberp->aboveLoopp());
    if (!templatep || !templatep->hasGParam()) return nullptr;
    const AstClass* const clonep = AstNode::cast<AstClass>(templatep->user4p());
    if (!clonep) return nullptr;
    T* const newp = AstNode::cast<T>(memberMap.findMember(clonep, memberp->name()));
    UASSERT_OBJ(newp, memberp, "Default clone lacks member");
    return newp;
}

class ParamProcessor final {
    // NODE STATE - Local
    //   AstVar::user3()        // int    Global parameter number (for naming new module)
    //                          //        (0=not processed, 1=iterated, but no number,
    //                          //         65+ parameter numbered)
    // NODE STATE - Shared with ParamVisitor
    //   AstNodeModule::user2() // bool   True if processed
    //   AstGenFor::user2()     // bool   True if processed
    //   AstVar::user2()        // bool   True if constant propagated
    //   AstIfaceRefDType::user2()      // bool   True if visited
    //   AstClassRefDType::user2()      // bool   True if visited
    //   AstNodeModule::user3p()  // AstNodeModule* Unaltered copy of a module an instance copy
    //                               evaluated items in before it was specialized, see
    //                               keepOriginal; specializations are cloned from it.
    //   AstNodeModule:user4p() // AstNodeModule* Class template's default specialization
    //   AstIfaceRefDType::user3p() // AstIfaceRefDType* The same reference in the copy of its
    //                                  module in user3p, see recordOriginalIrefs
    const VNUser2InUse m_inuser2;
    const VNUser3InUse m_inuser3;
    const VNUser4InUse m_inuser4;
    // User1 used by constant function simulations

    // TYPES
    // Note may have duplicate entries
    // Interface port, and the interface its pin connects
    using IfaceRefRefs = std::deque<std::pair<AstIfaceRefDType*, AstIface*>>;

    // STATE
    // Values of pins already widthed to their parameter's type, to name the specialization by
    // (see evalTypedPins), each owned until taken
    std::unordered_map<const AstPin*, AstConst*> m_pinNormedValues;
    // Copies of values of parameters of an explicit type, by pin, before they are folded (see
    // typedPinValues), each owned until taken
    std::unordered_map<const AstPin*, AstNode*> m_typedPinValues;
    // Copy of each location with all warnings off (see quietLocations). Locations are never
    // deleted.
    mutable std::unordered_map<FileLine*, FileLine*> m_quietFlps;
    mutable FileLine* m_quietFlp = nullptr;  // A location with all warnings off
    using CloneMap = std::unordered_map<const AstNode*, AstNode*>;
    struct ModInfo final {
        AstNodeModule* const m_modp;  // Module with specified name
        CloneMap m_cloneMap;  // Map of old-varp -> new cloned varp
        explicit ModInfo(AstNodeModule* modp)
            : m_modp{modp} {}
    };
    // Key of a created module flavor, see modKey
    using ModKey = std::pair<const AstNodeModule*, std::string>;
    struct ModKeyHash final {
        size_t operator()(const ModKey& key) const {
            return (V3Hash{key.first} + key.second).value();
        }
    };
    // Created module flavors. A class in a key stays valid, as V3Param deletes classes only at
    // its end, and a failed clone before it is added.
    std::unordered_map<ModKey, ModInfo, ModKeyHash> m_modNameMap;
    // Module -> level -> a later module in its list, the modules after it up to that one all of
    // no greater level, so a search for where a clone of that level or a greater one goes jumps
    // there. A module inserted between them by deepCloneModule has a smaller level, as its search
    // stopped before a module of no greater level. No other node is inserted between modules
    // during V3Param. Ordered by level, as a search takes the jump of the greatest level not
    // above its own.
    std::unordered_map<const AstNodeModule*, std::map<int, AstNodeModule*>> m_insertJumps;
    VDouble0 m_statInsertSteps;  // Modules passed or jumped from to find where clones go
    VDouble0 m_statRetargetWalks;  // Cell paths followed to retarget interface references
    VDouble0 m_statSpecializations;  // Modules and classes made by specialization

    std::map<const std::string, std::string>
        m_longMap;  // Hash of very long names to unique identity number
    std::set<std::string> m_longSuffixes;  // Digest suffixes used by m_longMap

    // All module names, both loaded from source code and generated by this visitor
    VStringSet m_allModuleNames;
    VStringSet m_virtIfaceNames;  // Interfaces with a virtual interface reference
    // Context of upward references each module specialized for one was copied for, by name
    std::unordered_map<string, string> m_upwardContexts;
    // Module each specialization was cloned from. Clones are deleted only after the pass.
    std::unordered_map<const AstNodeModule*, const AstNodeModule*> m_cloneSources;
    // Type or typedef of a template -> the same in its default clone. Templates are not deleted
    // during V3Param, but their types can be, so a key is used only for a node still in one.
    std::unordered_map<const AstNode*, AstNode*> m_defaultCloneTypes;
    // Type or typedef of a module -> the same in the copy keepOriginal kept of it
    std::unordered_map<const AstNode*, AstNode*> m_originalTypes;

    // Scopes declaring the classes named in type values. V3Param deletes or moves declarations a
    // search may have passed only when expanding generate constructs, which forget them first,
    // or once done naming.
    VDTypeNameScopes::SearchCache m_scopeCache;
    // Types typedefs resolve to for widthing a copy, see closedTypedefType
    mutable std::unordered_map<const AstTypedef*, AstNodeDType*> m_closedTypedefTypes;
    // Each class reference being specialized, and struct and union deparamTypeClasses() is in,
    // to the number of class references being specialized when it was entered
    std::unordered_map<const AstNodeDType*, int> m_deparamTypesInProgress;
    // Class references being deparameterized, see classRefDeparam()
    std::unordered_set<const AstNode*> m_deparamClassRefps;
    int m_deparamClassDepth = 0;  // Number of class references being specialized
    // The class reference whose specialization is being made, so whose parameters are named
    const AstClassRefDType* m_selfClassRefp = nullptr;
    bool m_selfNamed = false;  // A parameter value named m_selfClassRefp, see paramValueString()
    string m_selfName;  // Name of m_selfClassRefp's specialization, once known

    CloneMap m_originalParams;  // Map between parameters of copied parameteized classes and their
                                // original nodes

    std::map<const std::string, std::string> m_valueNames;  // Parameter value text to its name
    std::set<std::string> m_valueSuffixes;  // Digest suffixes used by m_valueNames
    // Number of digest hex digits in a name. With 8 digits, a collision between names made in
    // different runs, such as those of different hierarchical blocks, is unlikely. Within one
    // run, digestSuffix resolves a collision by lengthening the later text's suffix, which can
    // then differ between runs.
    static constexpr std::string::size_type DIGEST_DIGITS = 8;

    AstNodeModule* m_modp = nullptr;  // Current module being processed
    // Copies of cells being specialized by hierPinIfacep, to their originals
    std::unordered_map<const AstNode*, const AstCell*> m_copyOriginals;
    std::unordered_set<const AstCell*> m_copiedCells;  // Originals of m_copyOriginals
    // Modules hierPinIfacep found for each cell, by instance name, which the cell gets in turn,
    // or nullptr if not resolved. Those found while visiting a module's body may differ, as
    // visiting changes it.
    using CopyModps
        = std::unordered_map<const AstCell*, std::unordered_map<string, AstNodeModule*>>;
    CopyModps m_copyModps;
    CopyModps m_bodyCopyModps;
    // hierPinIfacep met an actual of a copy it cannot resolve, or a cycle, so resolves no further
    bool m_copyStopped = false;
    // Whether each module has a type query of a hierarchical reference, see linkIfaceTypeQueries
    std::unordered_map<const AstNodeModule*, bool> m_typeQueryXRefMods;
    bool m_visitCells = false;  // ParamVisitor specializes m_visitModp's cells, after its body
    // Most copies hierPinIfacep specializes within each other. A sanitizer build overflows an
    // 8 MiB stack with a few hundred.
    static constexpr size_t COPY_DEPTH_MAX = 64;
    // Defparam values copyDefparams found but could not register, until registered when visited:
    // "instance.parameter" path -> the last of those defparams of it
    std::unordered_map<string, FileLine*> m_copyDefparamsUnknown;
    // Cells specialized in their turn, with the module each was specialized to, see copyModp.
    // With the module, as a check that the cell still refers to it. Only looked up.
    std::set<std::pair<const AstCell*, const AstNodeModule*>> m_specializedCells;
    // What the parameter values of a copy refer to, see refersToTemplate
    struct ParamDeps final {
        std::vector<AstNode*> m_roots;  // The values
        // Items each refers to directly
        std::unordered_map<const AstNode*, std::vector<AstNode*>> m_targets;
    };
    // Instances of modules not visited yet whose constant defparams are registered for copies
    std::unordered_map<const AstNodeModule*, std::unordered_set<string>> m_copyDefparamScopes;
    // Module instance names a copy's specialization replaced, to restore after it
    std::vector<std::pair<AstNodeModule*, string>> m_copyInstanceNames;
    // Items of each scope, a module or generate block, by name, found when first searched, and
    // updated by ParamVisitor for the module it visits, as visiting changes it. The nodes are not
    // deleted before the end of V3Param.
    std::unordered_map<const AstNode*, std::unordered_map<string, AstNode*>> m_scopeItems;
    // Defparams of each module, also in unnamed generate blocks, see defParams. A module is not
    // deleted before the end of V3Param, except a duplicate specialization, which never is a key.
    std::unordered_map<const AstNodeModule*, std::vector<AstDefParam*>> m_defParams;
    // The parameters of each module whose defaults read others, see defaultReadsOwnParams
    std::unordered_map<const AstNodeModule*, std::unordered_set<const AstVar*>> m_ownParams;
    // Each parameter of a module as written, kept before any is elaborated, as elaborating a
    // template as the specialization of a reference giving it no values folds the values and
    // types of its parameters in place
    std::unordered_map<const AstNode*, AstNode*> m_writtenParams;
    // Type parameters whose default as written names a declaration of their module (see
    // defaultNamesModuleDecl), found before any template is elaborated, as elaborating a template
    // as the specialization of a reference giving it no values folds its defaults in place. Only
    // tested for membership, never iterated, and the templates are not deleted while it is read.
    std::unordered_set<const AstParamTypeDType*> m_defaultsNamingModuleDecls;
    // Whether the defaults as written of a module's or class's parameters are circular somewhere
    std::unordered_map<const AstNodeModule*, bool> m_defaultsCircular;
    // What is known of the parameters of the module a reference names, for all its pins, so is
    // found once for it: whether each kept parameter reads one that differs (see
    // readsChangedParam), and a pin with the value of each declared with a type (see
    // newDependentDefaultValue)
    struct RefParams final {
        std::unordered_map<const AstNode*, bool> m_changed;  // See readsChangedParam
        AstPin* m_valuesp = nullptr;  // The pins of the values, see newOwnParamValues; owned
        bool m_valuesMade = false;  // Whether m_valuesp was made
        std::unordered_set<const AstVar*> m_uncomputable;  // Of those, the values not computable
        RefParams() = default;
        ~RefParams() {
            if (m_valuesp) VL_DO_DANGLING(m_valuesp->deleteTree(), m_valuesp);
        }
        VL_UNCOPYABLE(RefParams);
    };
    RefParams* m_refParamsp = nullptr;  // For the reference being named
    // Enum of each enum item passed, see enumOf, and items found final, also only for searches in
    // a container, see TemplateSearch::recordFinal. Kept while the module ParamVisitor visits
    // does not change, as it deletes and moves nodes only in the module it visits, and an item's
    // module and finality, for a container, depend only on modules not visited in between.
    std::unordered_map<const AstNode*, AstNode*> m_enumps;
    std::unordered_set<const AstNode*> m_finalps;
    std::unordered_map<const AstNodeModule*, std::unordered_set<const AstNode*>>
        m_containerFinalps;
    // Generate block of each item recorded for the module ParamVisitor visits
    std::unordered_map<const AstNode*, const AstGenBlock*> m_visitItemBlocks;
    // Modules whose parameters all have values, checked once (see nodeDeparamCommon)
    std::unordered_set<const AstNodeModule*> m_paramsValuedModps;
    VDouble0 m_statStmtScans;  // Statements scanned for references

    // Database to get lib-create wrapper that matches parameters in hierarchical Verilation
    ParameterizedHierBlocks m_hierBlocks;
    // Default parameter values key:parameter name, value:default value (can be nullptr)
    using DefaultValueMap = std::map<std::string, AstNode*>;
    // Default parameter values of hierarchical blocks
    std::map<AstNodeModule*, DefaultValueMap> m_defaultParameterValues;
    // Module -> a defparam in it or below it, or nullptr (see nestedDefparamp)
    std::map<const AstNodeModule*, const AstPin*> m_nestedDefparamps;
    // "instance.parameter" path -> value of a defparam, see ParamVisitor::visit(AstDefParam).
    // Ordered, to find the values for the instances below a path (see defparamValuesKey).
    struct DefparamSetting final {
        AstNode* m_valuep;  // The value
        FileLine* m_flp;  // The defparam giving it
        string m_scope;  // Path of the instance of the module of the defparam
        std::vector<AstNode*> m_loserps;  // Values of earlier defparams, to check
    };
    std::map<std::string, DefparamSetting> m_defparamValues;
    // Instance name -> original name of its module, for instances deparameterized so far
    std::unordered_map<string, string> m_instanceOrigNames;
    // Module name -> whether a class in it or below it refers to its instance (see
    // hasInstanceClasses), by name, as modules are created and deleted
    std::map<std::string, bool> m_instanceClasses;
    // Module name before per-instance copying -> number of instances seen so far
    std::map<std::string, int> m_instanceCounts;
    std::vector<FileLine*> m_defparamsSeen;  // Locations of defparam pins, in order seen
    // Locations of defparam pins selecting through generate blocks sharing a name
    std::unordered_set<const FileLine*> m_defparamsSharedName;
    // A visit of a defparam V3LinkDot checks, in a specialization of its module
    struct CheckedVisit final {
        string modName;  // The specialization, none for a path from $root
        string genHier;  // The generate blocks the defparam is in
        string cellPath;  // Its path to an instance, and in it to the parameter
        string paramName;
    };
    // A defparam V3LinkDot checks from each instance of its module, see defparamChecked
    struct CheckedDefparam final {
        bool sharedName = false;  // Its path selects through generate blocks sharing a name
        AstNode* valuep = nullptr;  // Its value
        std::vector<CheckedVisit> visits;
    };
    std::unordered_map<FileLine*, CheckedDefparam> m_defparamsChecked;  // By location
    std::vector<FileLine*> m_defparamsCheckedOrder;  // m_defparamsChecked keys, in order seen
    // Locations of the pins of those, setting a parameter, in order seen
    std::vector<FileLine*> m_defparamSelectPins;
    // The instances built, once all are, for checking defparams; see builtInstances
    struct BuiltInstances final {
        std::unordered_map<string, string> origNames;  // Instance path -> its module's
        // Module name -> keys of origNames, its instances
        std::unordered_map<string, std::vector<const string*>> byModule;
        std::vector<const string*> paths;  // Keys of origNames, sorted
    };
    std::unique_ptr<BuiltInstances> m_builtp;
    AstNetlist* const m_netlistp;  // The design
    // Values of defparams for instances under them, by path, with the defparam and the instance
    // of its module, in order registered
    std::vector<std::tuple<string, FileLine*, string>> m_defparamInstanceValues;
    // A value a defparam's pin gave, folded, and the scope of the defparam (see
    // AstPin::defparamScope)
    struct DefparamValue final {
        AstNode* valuep = nullptr;
        std::unordered_set<int> scopes;  // Of the defparams giving it, the last of each
    };
    // Paths of parameters a defparam set, with their values
    std::unordered_map<string, DefparamValue> m_defparamTargets;
    // Locations of defparams with a value given by their pin, with their scopes (see
    // AstPin::defparamScope) and that value
    std::unordered_map<const FileLine*, std::pair<int, AstNode*>> m_defparamFolded;
    std::unordered_set<const FileLine*> m_defparamsDiffering;  // Reported, see nodeDeparam
    // Paths of parameters defparams set to different values, reported so
    std::unordered_set<string> m_defparamTargetsDiffering;
    std::set<const FileLine*> m_defparamsMatched;  // Locations of defparams naming an instance
    // Copy of a module with a defparam below, shared by instances given the same defparam
    // values (see nodeDeparamCommon) -> path of its first instance, which its body is
    // elaborated as
    std::unordered_map<const AstNodeModule*, string> m_defparamCopyPaths;
    // Path of another instance of such a copy -> path of its first instance, which the
    // defparams below it are matched and recorded with (see sharedParamPath)
    std::unordered_map<string, string> m_sharedInstancePaths;
    // Values of defparams for instances under them, by path, with the defparam, in order
    // registered (see defparamValueSite)
    std::vector<std::pair<string, FileLine*>> m_defparamValueSites;
    VNDeleter m_deleter;  // Used to delay deletion of nodes

    // Guard against infinite recursion in classTypeMatchesDefaultClone slow path
    std::unordered_set<const AstClass*> m_defaultCloneInProgress;

    std::vector<AstClass*> m_specializedClassps;  // Classes specialized since last drained

    // member names cached for fast lookup
    VMemberMap m_memberMap;

    // Type references in declarations linked to an inherited typedef. Declarations stay in the
    // tree until after ParamClassRefDTypeRelinkVisitor, which reads these.
    std::unordered_set<const AstRefDType*> m_inheritedTypeRefs;
    const AstNodeModule* m_visitModp = nullptr;  // Module whose references ParamVisitor queued
    bool m_visitBaseQueued = false;  // ParamVisitor queued m_visitModp's base, to specialize it
    std::unordered_set<const AstNode*> m_inheritBaseps;  // Bases specialized for a lookup
    // Members of a class by name, including the nested classes VMemberMap omits, and its
    // parameters also by position, as V3LinkDot names positional pins. Built on first use.
    // During V3Param members are only added, under new names, and classes are only deleted at
    // its end, so an entry stays valid.
    using MembersByName = std::unordered_map<std::string, AstNode*>;
    std::unordered_map<const AstClass*, MembersByName> m_classMembers;

    // METHODS

    // Call f on each parameter declared in a named block, task or function of the module
    template <typename T_Callable>
    static void foreachScopedParam(AstNodeModule* modp, T_Callable&& f) {
        // Only a defparam can override these (IEEE 1800-2023 23.10). Parameters in generate
        // blocks are local, so not searched.
        for (AstNode* stmtp = modp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            if (VN_IS(stmtp, NodeProcedure) || VN_IS(stmtp, NodeFTask)
                || VN_IS(stmtp, NodeCoverOrAssert)) {
                stmtp->foreach([&](AstVar* varp) {
                    if (varp->isGParam()) f(varp);
                });
            }
        }
    }
    static void makeSmallNames(AstNodeModule* modp) {
        std::vector<int> usedLetter;
        usedLetter.resize(256);
        const auto nameVar = [&](AstVar* varp) {
            char ch = varp->name()[0];
            ch = std::toupper(ch);
            if (ch < 'A' || ch > 'Z') ch = 'Z';
            varp->user3(usedLetter[static_cast<int>(ch)] * 256 + ch);
            usedLetter[static_cast<int>(ch)]++;
        };
        // Pass 1, assign first letter to each gparam's name
        for (AstNode* const stmtp : modp->stmtspList()) {
            if (AstVar* const varp = VN_CAST(stmtp, Var)) {
                if (varp->isGParam() || varp->isIfaceRef()) nameVar(varp);
            } else if (AstParamTypeDType* const typep = VN_CAST(stmtp, ParamTypeDType)) {
                const char ch = 'T';
                typep->user3(usedLetter[static_cast<int>(ch)] * 256 + ch);
                usedLetter[static_cast<int>(ch)]++;
            }
        }
        // Last, so the names of module-level parameters do not change
        foreachScopedParam(modp, nameVar);
    }
    static string paramSmallName(AstNodeModule* modp, AstNode* varp) {
        if (varp->user3() <= 1) makeSmallNames(modp);
        int index = varp->user3() / 256;
        const char ch = varp->user3() & 255;
        string st = cvtToStr(ch);
        while (index) {
            st += cvtToStr(static_cast<char>((index % 25) + 'A'));
            index /= 26;
        }
        return st;
    }

    template <typename T_Cons>
    string consItemsString(const T_Cons* consp) {
        string key = "{";
        for (const auto* const itemp : consp->itemspList()) {
            if (itemp->keyp()) key += paramValueString(itemp->keyp()) + ":";
            key += paramValueString(itemp->valuep()) + ",";
        }
        if (consp->defaultp()) key += "default:" + paramValueString(consp->defaultp()) + ",";
        return key + "}";
    }

    // 'name' of 'declp' qualified by the names of the nodes declaring it, up to its design unit,
    // as same-named declarations may be in different packages, classes, modules or generate
    // blocks. Design units are not nested and have unique names. Prepending copies the name once
    // per enclosing node, which is quadratic only in the nesting depth.
    string scopedName(const AstNode* declp, string name) {
        for (const AstNode* outerp = declp;
             (outerp = VDTypeNameScopes::declaringScopep(outerp, &m_scopeCache));) {
            name = outerp->name() + "::" + name;
            if (VN_IS(outerp, NodeModule) && !VN_IS(outerp, Class)) break;
        }
        return name;
    }
    string paramValueString(const AstNode* nodep) {
        if (const AstRefDType* const refp = VN_CAST(nodep, RefDType)) {
            nodep = refp->skipRefToNonRefp();
        }
        string key = nodep->name();
        // A value is named with its type, as the type of an operand, e.g. a queue bound, can
        // change the value
        if (VN_IS(nodep, NodeCons)) {
            key = nodep->typeName() + "<"s + paramValueString(nodep->dtypep()) + ">";
        }
        const AstConst* const constp = VN_CAST(nodep, Const);
        if (constp && constp->num().isString()) {
            // Escaped, so a string cannot imitate the separators of an aggregate value
            key = '"'
                  + VString::quoteAny(VString::quoteBackslash(constp->num().toString()), '"', '\\')
                  + '"';
        } else if (constp && constp->num().isDouble()) {
            // By its bits, as distinct values, e.g. NaNs, can have the same text
            V3Number bits{&constp->num(), 64};
            bits.opRealToBits(constp->num());
            key = "real:" + bits.ascii();
        } else if (const AstIfaceRefDType* const ifrtp = VN_CAST(nodep, IfaceRefDType)) {
            if (ifrtp->cellp() && ifrtp->cellp()->modp()) {
                key = ifrtp->cellp()->modp()->name();
            } else if (ifrtp->ifacep()) {
                key = ifrtp->ifacep()->name();
            } else {
                nodep->v3fatalSrc("Can't parameterize interface without module name");
            }
            // A modport is part of the type (IEEE 1800-2023 25.9)
            if (!ifrtp->modportName().empty()) key += "." + ifrtp->modportName();
        } else if (const AstNodeUOrStructDType* const dtypep
                   = VN_CAST(nodep, NodeUOrStructDType)) {
            if (!key.empty()) key = scopedName(dtypep, key);  // As for classes
            key += " ";
            key += dtypep->verilogKwd();
            key += " {";
            for (const AstNode* const memberp : dtypep->memberspList()) {
                key += paramValueString(memberp);
                key += ";";
            }
            key += "}";
        } else if (const AstMemberDType* const dtypep = VN_CAST(nodep, MemberDType)) {
            key += " ";
            key += paramValueString(dtypep->subDTypep());
        } else if (const AstBasicDType* const dtypep = VN_CAST(nodep, BasicDType)) {
            if (dtypep->isSigned()) key += " signed";
            if (dtypep->isRanged()) {
                key += "[" + cvtToStr(dtypep->left()) + ":" + cvtToStr(dtypep->right()) + "]";
            }
        } else if (const AstPackArrayDType* const dtypep = VN_CAST(nodep, PackArrayDType)) {
            key += "[";
            key += cvtToStr(dtypep->left());
            key += ":";
            key += cvtToStr(dtypep->right());
            key += "] ";
            key += paramValueString(dtypep->subDTypep());
        } else if (const AstPattern* const patp = VN_CAST(nodep, Pattern)) {
            // A parameter override pattern, keyed before the specialized module types it
            key += "'{";
            for (const AstPatternItem* const memp : patp->itemspList()) {
                if (memp->isDefault()) key += "default";
                if (const AstText* const textp = VN_CAST(memp->keyp(), Text)) {
                    key += textp->text();
                } else if (memp->isBareTypeKey()) {
                    // Not yet known to be a type or a member
                    key += memp->keyp()->name() + "/" + paramValueString(memp->keyp());
                } else if (memp->keyp()) {
                    key += paramValueString(memp->keyp());
                }
                key += ":";
                if (memp->repp()) key += paramValueString(memp->repp()) + "x";
                for (const AstNodeExpr* const valuep : memp->lhsspList()) {
                    key += paramValueString(valuep) + ";";
                }
                key += ",";
            }
            key += "}";
        } else if (const AstConsArray* const consArrayp = VN_CAST(nodep, ConsArray)) {
            // Include the indices and the default, as with a default the items may be sparse
            key += "{";
            for (const AstConsArrayItem* itemp = consArrayp->itemsp(); itemp;
                 itemp = VN_AS(itemp->nextp(), ConsArrayItem)) {
                key += cvtToStr(itemp->index()) + ":" + paramValueString(itemp->valuep()) + ",";
            }
            if (consArrayp->defaultp()) {
                key += "default:" + paramValueString(consArrayp->defaultp()) + ",";
            }
            key += "}";
        } else if (const AstConsStruct* const consp = VN_CAST(nodep, ConsStruct)) {
            key += "{";
            for (const AstConsStructItem* const itemp : consp->itemspList()) {
                key += paramValueString(itemp->valuep());
                key += ",";
            }
            key += "}";
        } else if (const AstConsAssoc* const consp = VN_CAST(nodep, ConsAssoc)) {
            key += paramItemsString(nullptr, consp->defaultp(), consp->itemsp());
        } else if (const AstConsDynArray* const consp = VN_CAST(nodep, ConsDynArray)) {
            key += paramItemsString(consp->sizep(), consp->defaultp(), consp->itemsp());
        } else if (const AstConsQueue* const consp = VN_CAST(nodep, ConsQueue)) {
            key += paramItemsString(consp->sizep(), consp->defaultp(), consp->itemsp());
        } else if (const AstConsWildcard* const consp = VN_CAST(nodep, ConsWildcard)) {
            key += consItemsString(consp);
        } else if (const AstClassRefDType* const classRefp = VN_CAST(nodep, ClassRefDType)) {
            // classp() is set, as unresolved class references would have errored in LinkDot
            UASSERT_OBJ(classRefp->classp(), classRefp,
                        "ClassRefDType has null classp in paramValueString");
            // By the name of the class, which for a specialization holds its parameter values,
            // qualified by its scopes
            key = classRefp->classp()->name();
            if (classRefp == m_selfClassRefp) {
                m_selfNamed = true;
                key = m_selfName.empty() ? key + "#(^)" : m_selfName;
            } else if (classRefp->paramsp()) {
                // Left unspecialized in a template, see deparamTypeClasses()
                key += "#(";
                for (const AstPin* const pinp : VNList<AstPin>{classRefp->paramsp()}) {
                    key += pinp->name() + "=" + paramValueString(pinp->exprp()) + ",";
                }
                key += ")";
            }
            key = scopedName(classRefp->classp(), key);
        } else if (const AstUnpackArrayDType* const dtypep = VN_CAST(nodep, UnpackArrayDType)) {
            // Name containers by their elements as above, not by prettyDTypeName(), which names
            // classes without the nodes declaring them
            key = paramValueString(dtypep->subDTypep()) + "$" + cvtToStr(dtypep->declRange());
        } else if (const AstQueueDType* const dtypep = VN_CAST(nodep, QueueDType)) {
            key = paramValueString(dtypep->subDTypep()) + "$[$";
            if (dtypep->boundp()) {
                AstNode* const boundp = V3Const::constifyEdit(dtypep->boundp()->cloneTree(false));
                if (const AstConst* const boundConstp = VN_CAST(boundp, Const)) {
                    key += ":" + cvtToStr(boundConstp->toSInt());
                }
                VL_DO_DANGLING(boundp->deleteTree(), boundp);
            }
            key += "]";
        } else if (const AstDynArrayDType* const dtypep = VN_CAST(nodep, DynArrayDType)) {
            key = paramValueString(dtypep->subDTypep()) + "$[]";
        } else if (const AstAssocArrayDType* const dtypep = VN_CAST(nodep, AssocArrayDType)) {
            key = paramValueString(dtypep->subDTypep()) + "$["
                  + paramValueString(dtypep->keyDTypep()) + "]";
        } else if (const AstWildcardArrayDType* const dtypep
                   = VN_CAST(nodep, WildcardArrayDType)) {
            key = paramValueString(dtypep->subDTypep()) + "$[*]";
        } else if (const AstEnumDType* const dtypep = VN_CAST(nodep, EnumDType)) {
            // With the items, as prettyDTypeName() omits them, yet a specialization of a class
            // may declare an enumeration of the same name with other values
            if (!key.empty()) key = scopedName(dtypep, key);  // As for classes
            key += " enum {";
            for (const AstEnumItem* const itemp : dtypep->originalOrThisDTypep()->itemspList()) {
                const AstConst* const constp = VN_CAST(itemp->valuep(), Const);
                key += itemp->name() + "=" + (constp ? constp->num().ascii() : "?") + ";";
            }
            key += "}";
        } else if (const AstNodeDType* const dtypep = VN_CAST(nodep, NodeDType)) {
            key += dtypep->prettyDTypeName(true);
        } else if (VN_IS(nodep, Unbounded)) {
            key = "$";
        }
        UASSERT_OBJ(!key.empty(), nodep, "Parameter yielded no value string");
        return key;
    }
    // As paramValueString(), for the size, items, each with any key, and default of a container
    template <typename T_Item>
    string paramItemsString(const AstNodeExpr* sizep, const AstNodeExpr* defaultp,
                            T_Item* itemsp) {
        string key = "{";
        if (sizep) key += "size:" + paramValueString(sizep) + ",";
        for (const T_Item* const itemp : VNList<T_Item>{itemsp}) {
            if (itemp->keyp()) key += paramValueString(itemp->keyp()) + ":";
            key += paramValueString(itemp->valuep()) + ",";
        }
        if (defaultp) key += "default:" + paramValueString(defaultp) + ",";
        return key + "}";
    }

    // Return a name suffix for 'text' from its SHA-512 digest. Hierarchical blocks are
    // Verilated in separate runs, where a counter would restart, but the digest is the same in
    // every run. Use the shortest digest prefix of at least DIGEST_DIGITS digits that is not
    // already in 'usedr', and add it to 'usedr'.
    static string digestSuffix(const string& text, std::set<string>& usedr) {
        const string hex = VHashSha512{text}.digestHex();
        // Force collisions of the prefixes -- for testing only
        string::size_type digits = v3Global.opt.debugCollision() ? 1 : DIGEST_DIGITS;
        while (digits < hex.size() && !usedr.insert(hex.substr(0, digits)).second) ++digits;
        return hex.substr(0, digits);
    }
    string paramValueNumber(AstNode* nodep) {
        // All call sites resolve through skipRefToNonRefp() or pass non-DType
        // nodes, so nodep should never be a bare RefDType here.
        if (VN_IS(nodep, RefDType)) {  // LCOV_EXCL_LINE
            nodep->v3fatalSrc("Unexpected RefDType in paramValueNumber");  // LCOV_EXCL_LINE
        }
        // Name the value by its text, which is the same for equal values or types in every run.
        // V3Hasher is unsuitable, as it hashes node pointers, which can differ for equal types.
        // V3Hash of a string is unsuitable, as std::hash varies between C++ libraries.
        return textNumber(paramValueString(nodep));
    }
    // Name for a text, the same in every run
    string textNumber(const string& text) {
        const auto pair = m_valueNames.emplace(text, "");
        if (pair.second) pair.first->second = "z" + digestSuffix(text, m_valueSuffixes);
        return pair.first->second;
    }
    // The parameter pins 'paramsp' of a reference to 'srcModp', in the order their parameters
    // are declared, so a specialization is named the same whatever the order of named pins
    static std::vector<AstPin*> pinsAsDeclared(AstPin* paramsp, const AstNodeModule* srcModp) {
        std::vector<AstPin*> pinps;
        // Order of each parameter given among them, 0 if not found among the statements of
        // srcModp, as a parameter of another class, by a search stopping once all are found
        std::unordered_map<const AstNode*, size_t> orders;
        for (AstPin* const pinp : VNList<AstPin>{paramsp}) {
            pinps.push_back(pinp);
            orders.emplace(pinParamp(pinp), 0);
        }
        size_t found = 0;
        for (const AstNode* stmtp = srcModp->stmtsp(); stmtp && found < orders.size();
             stmtp = stmtp->nextp()) {
            const auto it = orders.find(stmtp);
            if (it != orders.end()) it->second = ++found;
        }
        // A pin of a parameter not found keeps its place after the others
        const auto sortKey = [&orders](const AstPin* pinp) {
            const size_t order = orders.at(pinParamp(pinp));
            return order ? order : SIZE_MAX;
        };
        std::stable_sort(pinps.begin(), pinps.end(), [&](const AstPin* ap, const AstPin* bp) {
            return sortKey(ap) < sortKey(bp);
        });
        return pinps;
    }
    static const AstNode* pinParamp(const AstPin* pinp) {
        if (pinp->modPTypep()) return pinp->modPTypep();
        return pinp->modVarp();
    }
    string moduleCalcName(const AstNodeModule* srcModp, const string& longname) {
        string newname = longname;
        if (longname.length() > 30) {
            const auto pair = m_longMap.emplace(longname, "");
            if (pair.second) {
                // We use all upper case above, so lower here can't conflict
                pair.first->second
                    = srcModp->name() + "__pi" + digestSuffix(longname, m_longSuffixes);
            }
            newname = pair.first->second;
        }
        UINFO(4, "Name: " << srcModp->name() << "->" << longname << "->" << newname);
        return newname;
    }

public:
    static AstNodeDType* arraySubDTypep(AstNodeDType* nodep) {
        // If an unpacked array, return the subDTypep under it
        if (const AstUnpackArrayDType* const adtypep = VN_CAST(nodep, UnpackArrayDType)) {
            return adtypep->subDTypep();
        }
        // We have not resolved parameter of the child yet, so still
        // have BracketArrayDType's. We'll presume it'll end up as assignment
        // compatible (or V3Width will complain).
        if (const AstBracketArrayDType* const adtypep = VN_CAST(nodep, BracketArrayDType)) {
            return adtypep->subDTypep();
        }
        return nullptr;
    }
    // Peel all unpacked-array layers to reach the innermost subDTypep.
    // Used for multi-dim iface arrays where port dtype is nested UnpackArrayDType.
    static AstNodeDType* arraySubDTypeDeepp(AstNodeDType* nodep) {
        while (AstNodeDType* const subp = arraySubDTypep(nodep)) nodep = subp;
        return nodep;
    }

private:
    static bool isString(AstNodeDType* nodep) {
        if (AstBasicDType* const basicp = VN_CAST(nodep->skipRefToNonRefp(), BasicDType))
            return basicp->isString();
        return false;
    }
    void collectPins(CloneMap* clonemapp, AstNodeModule* modp, bool originalIsCopy) {
        // Grab all I/O so we can remap our pins later
        for (AstNode* const stmtp : modp->stmtspList()) {
            const AstNode* originalParamp = nullptr;
            if (AstVar* const varp = VN_CAST(stmtp, Var)) {
                if (varp->isIO() || varp->isGParam() || varp->isIfaceRef()) {
                    // Cloning saved a pointer to the new node for us, so just follow that link.
                    originalParamp = varp->clonep();
                }
            } else if (AstParamTypeDType* const ptp = VN_CAST(stmtp, ParamTypeDType)) {
                if (ptp->isGParam()) originalParamp = ptp->clonep();
            }
            if (originalIsCopy) originalParamp = m_originalParams[originalParamp];
            if (originalParamp) clonemapp->emplace(originalParamp, stmtp);
        }
        foreachScopedParam(modp, [&](AstVar* varp) {
            const AstNode* const originalParamp = varp->clonep();
            clonemapp->emplace(originalIsCopy ? m_originalParams[originalParamp] : originalParamp,
                               varp);
        });
    }
    void relinkPins(const CloneMap* clonemapp, AstPin* startpinp) {
        for (AstPin* const pinp : VNList<AstPin>{startpinp}) {
            if (pinp->modVarp()) {
                // Find it in the clone structure
                // UINFO(8,"Clone find 0x"<<hex<<(uint32_t)pinp->modVarp());
                const auto cloneiter = clonemapp->find(pinp->modVarp());
                UASSERT_OBJ(cloneiter != clonemapp->end(), pinp,
                            "Couldn't find pin in clone list");
                pinp->modVarp(VN_AS(cloneiter->second, Var));
            } else if (pinp->modPTypep()) {
                const auto cloneiter = clonemapp->find(pinp->modPTypep());
                UASSERT_OBJ(cloneiter != clonemapp->end(), pinp,
                            "Couldn't find pin in clone list");
                pinp->modPTypep(VN_AS(cloneiter->second, ParamTypeDType));
            }
            // Else not found in the module, so reported by V3LinkDot::linkDotParamed
        }
    }
    void relinkPinsByName(AstPin* startpinp, AstNodeModule* modp) {
        std::map<const string, AstVar*> nameToPin;
        for (AstNode* const stmtp : modp->stmtspList()) {
            if (AstVar* const varp = VN_CAST(stmtp, Var)) {
                if (varp->isIO() || varp->isGParam() || varp->isIfaceRef()) {
                    nameToPin.emplace(varp->name(), varp);
                }
            }
        }
        for (AstPin* const pinp : VNList<AstPin>{startpinp}) {
            if (const AstVar* const varp = pinp->modVarp()) {
                const auto varIt = vlstd::as_const(nameToPin).find(varp->name());
                UASSERT_OBJ(varIt != nameToPin.end(), varp,
                            "Not found in " << modp->prettyNameQ());
                pinp->modVarp(varIt->second);
            }
        }
    }
    // Return a defparam in the module or below it, also inside generate constructs, preferring
    // one with its value, that is set from outside its scope (see V3LinkDot)
    const AstPin* nestedDefparamp(const AstNodeModule* modp) {
        // Memoized, so each module is searched once
        const auto pair = m_nestedDefparamps.emplace(modp, nullptr);
        if (!pair.second) return pair.first->second;  // Searched, or being searched
        const AstPin* foundp = nullptr;
        const auto consider = [&foundp](const AstPin* pinp) {
            if (pinp && (!foundp || pinp->exprp())) foundp = pinp;
        };
        modp->exists([&](const AstCell* cellp) {
            for (const AstPin* const pinp : cellp->paramspList()) {
                if (!pinp->paramPath().empty()) consider(pinp);
            }
            if (cellp->modp()) consider(nestedDefparamp(cellp->modp()));
            return foundp && foundp->exprp();
        });
        pair.first->second = foundp;
        return foundp;
    }
    // Key of the defparam values given to the instances below the instance at 'path' by
    // defparams above it, so instances of a module with the same key can share a specialization:
    // each constant by its path relative to the instance, any other value by its full path,
    // unique to the instance. Values for the instance's own parameters are in its pins instead.
    // The defparams of the module or below it are registered for the instance its copy is
    // elaborated as, but some earlier, for a copy of an instance (see copyDefparams).
    string defparamValuesKey(const string& path) const {
        const string prefix = defparamPath(path) + ".";
        string key;
        for (auto it = m_defparamValues.lower_bound(prefix);
             it != m_defparamValues.end() && VString::startsWith(it->first, prefix); ++it) {
            const string relPath = it->first.substr(prefix.size());
            if (relPath.find('.') == string::npos) continue;
            const string& scope = it->second.m_scope;
            // The scope of a defparam setting a path under the prefix is the prefix's instance,
            // one below it, or one of its ancestors, so a shorter scope is an ancestor's
            if (scope.size() + 1 >= prefix.size()) continue;  // Not from above
            if (const AstConst* const constp = VN_CAST(it->second.m_valuep, Const)) {
                key += relPath + "=" + constp->name() + ";";
            } else {
                key += it->first + ";";
            }
        }
        return key;
    }
    // Return a hierarchical name without generate loop indices
    static string withoutIndices(const string& name) {
        string result;
        bool inIndex = false;
        for (const char c : name) {
            if (c == '[') {
                inIndex = true;
            } else if (c == ']') {
                inIndex = false;
            } else if (!inIndex) {
                result += c;
            }
        }
        return result;
    }
    // Name of an element of an arrayed instance selected as 'name', e.g. u[1], as given to the
    // element, e.g. u__BRA__1__KET__; or 'name' if it does not select by numbers
    static string elementName(const string& name) {
        size_t braPos = name.find('[');
        string result = name.substr(0, braPos);
        for (; braPos != string::npos; braPos = name.find('[', braPos + 1)) {
            const char* const startp = name.c_str() + braPos + 1;
            char* endp = nullptr;
            const long long index = std::strtoll(startp, &endp, 10);
            if (endp == startp || *endp != ']') return name;
            result += "__BRA__" + AstNode::encodeNumber(index) + "__KET__";
        }
        return result;
    }
    // Return if a defparam path, from the module it starts in, names the instance
    bool defParamNames(const string& path, const string& instanceName) const {
        // After the module come the generate blocks the defparam is in, without loop indices,
        // so a defparam in a generate loop applies in each iteration. A loop index written in
        // the path selects only that iteration.
        std::deque<string> relNames = VString::split(path, '.');
        const string anchor = relNames.front();
        relNames.pop_front();
        string scope = instanceName;
        for (auto it = relNames.crbegin(); it != relNames.crend(); ++it) {
            const size_t dotPos = scope.rfind('.');
            if (dotPos == string::npos) return false;
            const string name = scope.substr(dotPos + 1);
            // A generate loop iteration is named with its index, an element of an arrayed
            // instance with encoded indices
            if (it->find('[') == string::npos ? *it != withoutIndices(name)
                                              : (*it != name && elementName(*it) != name)) {
                return false;
            }
            scope.erase(dotPos);
        }
        // Instances above are deparameterized first; the top's name is its module's
        const auto origIt = m_instanceOrigNames.find(scope);
        return (origIt != m_instanceOrigNames.end() ? origIt->second : scope) == anchor;
    }
    // Return whether a class in the module, or in a module below it, refers to its instance
    bool hasInstanceClasses(const AstNodeModule* modp) {
        // A class is scoped once, so its code can only refer to one instance. A module below
        // counts too, as it can only be copied per instance if its parents are.
        // Interfaces are not copied, as a virtual interface may refer to any instance.
        if (!VN_IS(modp, Module)) return false;
        const auto pair = m_instanceClasses.emplace(modp->name(), false);
        if (!pair.second) return pair.first->second;  // Searched, or being searched
        const bool found = modp->exists([&](const AstNode* nodep) {
            if (const AstClass* const classp = VN_CAST(nodep, Class)) {
                return classp->instanceStateRefp() != nullptr;
            }
            const AstCell* const cellp = VN_CAST(nodep, Cell);
            return cellp && hasInstanceClasses(cellp->modp());
        });
        pair.first->second = found;
        return found;
    }
    // Check if parameter setting during instantiation is simple enough for hierarchical Verilation
    void checkSupportedParam(AstNodeModule* modp, AstPin* pinp) const {
        // ConsArray is not supported because that can not be set via -G
        // option.
        if (const AstVar* const modvarp = pinp->modVarp()) {
            // Nor can -G set a parameter in a named block, task or function, only a defparam
            if (!pinp->paramPath().empty()) {
                foreachScopedParam(modp, [&](const AstVar* varp) {
                    if (varp != modvarp) return;
                    pinp->v3warn(E_UNSUPPORTED, "Unsupported: defparam to a parameter in a named"
                                                " block, task or function of hierarchical block "
                                                    << AstNode::prettyNameQ(modp->origName()));
                });
            }
            bool supported = false;
            if (const AstConst* const constp = VN_CAST(pinp->exprp(), Const)) {
                supported = true;
                if (constp->num().isString()
                    && !V3HierBlock::stringParamPassable(constp->num().toString())) {
                    pinp->v3warn(E_UNSUPPORTED, "Unsupported: String value of hierarchical block"
                                                " parameter with newline, double quote, '/*',"
                                                " or whitespace before '//'");
                }
                // A string passed by -G is a number, so cannot give the parameter string type
                if (constp->num().isString() && modvarp->untypedParam()) {
                    pinp->v3warn(E_UNSUPPORTED,
                                 "Unsupported: String-typed value of untyped"
                                 " parameter "
                                     << modvarp->prettyNameQ() << " of hierarchical block "
                                     << AstNode::prettyNameQ(modp->origName()) << ".");
                }
            }
            if (!supported) {
                pinp->v3error(
                    AstNode::prettyNameQ(modp->origName())
                    << " has hier_block metacomment, hierarchical Verilation"
                    << " supports only integer/floating point/string and type param parameters");
            }
        } else if (const AstParamTypeDType* const typep = pinp->modPTypep()) {
            // Libraries are found by comparing values only
            pinp->v3warn(E_UNSUPPORTED, "Unsupported: Setting type parameter "
                                            << typep->prettyNameQ() << " of hierarchical block "
                                            << AstNode::prettyNameQ(modp->origName()));
        }
    }
    // Return the key of a flavor of srcModp
    static ModKey modKey(const AstNodeModule* srcModp, const string& name) {
        // Classes of the same name can be declared in different scopes, so a class flavor's name
        // alone does not identify it.
        return {VN_IS(srcModp, Class) ? srcModp : nullptr, name};
    }
    // Whether 'modp' is the clone that elaborates the default parameters of 'srcModp'
    bool isDefaultClone(const AstNodeModule* modp, const AstNodeModule* srcModp) const {
        return findDefaultClone(srcModp) == modp;
    }
    bool moduleExists(const string& modName) const {
        return m_allModuleNames.find(modName) != m_allModuleNames.end();
    }

    string parameterizedHierBlockName(AstNodeModule* modp, AstPin* paramPinsp) {
        // Create a unique name in the following steps
        //  - Make a long name that includes all parameters, that appear
        //    in the alphabetical order.
        //  - Hash the long name to get valid Verilog symbol
        UASSERT_OBJ(modp->hierBlock(), modp, "should be used for hierarchical block");

        std::map<string, AstNode*> pins;
        // Untyped parameters given a value by a pin
        std::unordered_set<string> untypedPins;

        for (AstPin* const pinp : VNList<AstPin>{paramPinsp}) {
            if (!pinp->exprp()) continue;  // An empty override keeps the default
            checkSupportedParam(modp, pinp);
            if (const AstVar* const varp = pinp->modVarp()) {
                if (varp->isGParam()) {
                    pins.emplace(varp->name(), pinp->exprp());
                    if (varp->untypedParam()) untypedPins.emplace(varp->name());
                }
            } else if (VN_IS(pinp->exprp(), BasicDType) || VN_IS(pinp->exprp(), NodeDType)) {
                pins.emplace(pinp->name(), pinp->exprp());
            }
        }

        const auto pair = m_defaultParameterValues.emplace(
            std::piecewise_construct, std::forward_as_tuple(modp), std::forward_as_tuple());
        if (pair.second) {  // Not cached yet, so check parameters
            // A separately compiled library cannot receive defparams aimed into its body
            if (const AstPin* const defparamp = nestedDefparamp(modp)) {
                // An internal parameter enables a bind to an instance path (see V3LinkCells)
                if (defparamp->modVarp() && defparamp->modVarp()->isInternal()) {
                    defparamp->v3warn(E_UNSUPPORTED,
                                      "Unsupported: bind to an instance path into hierarchical "
                                      "block "
                                          << AstNode::prettyNameQ(modp->origName()) << ".");
                } else {
                    defparamp->v3warn(E_UNSUPPORTED,
                                      "Unsupported: defparam inside hierarchical block "
                                          << AstNode::prettyNameQ(modp->origName()));
                }
            }
            // Using map with key=string so that we can scan it in deterministic order
            DefaultValueMap params;
            for (AstNode* const stmtp : modp->stmtspList()) {
                if (AstVar* const varp = VN_CAST(stmtp, Var)) {
                    if (varp->isGParam()) {
                        AstConst* const constp = VN_CAST(varp->valuep(), Const);
                        // constp can be nullptr if the parameter is not used to instantiate sub
                        // module. varp->valuep() is not constified yet in the case.
                        // nullptr means that the parameter is using some default value.
                        params.emplace(varp->name(), constp);
                    }
                } else if (AstParamTypeDType* const p = VN_CAST(stmtp, ParamTypeDType)) {
                    AstNode* const dtypep = static_cast<AstNode*>(p->skipRefp());
                    params.emplace(p->name(), dtypep);
                }
            }
            pair.first->second = std::move(params);
        }
        const auto paramsIt = pair.first;
        if (paramsIt->second.empty()) return modp->origName();  // modp has no parameter

        string longname = modp->origName();
        for (auto&& defaultValue : paramsIt->second) {
            const auto pinIt = pins.find(defaultValue.first);
            // If the pin does not have a value assigned, use the default one.
            const AstNode* const nodep = pinIt == pins.end() ? defaultValue.second : pinIt->second;
            // This longname is not valid as verilog symbol, but ok, because it will be hashed
            longname += "_" + defaultValue.first + "=";
            // constp can be nullptr

            if (const AstConst* const p = VN_CAST(nodep, Const)) {
                // Treat modules parameterized with the same values but with different type as the
                // same, unless the parameter takes the type of the value, which is not that of
                // the default
                const AstConst* const defValuep = VN_CAST(defaultValue.second, Const);
                if (untypedPins.count(defaultValue.first)
                    && !(defValuep && p->sameValueType(defValuep))) {
                    longname += cvtToStr(p->untypedParamWidth()) + (p->isSigned() ? "s'" : "'")
                                + p->num().ascii(false);
                } else {
                    longname += p->num().ascii(false);
                }
            } else if (nodep) {
                std::stringstream type;
                V3EmitV::verilogForTree(nodep, type);
                longname += type.str();
            }
        }
        UINFO(9, "       module params longname: " << longname);

        const auto iter = m_longMap.find(longname);
        if (iter != m_longMap.end()) return iter->second;  // Already calculated

        VHashSha512 hash;
        // Calculate hash using longname
        // The hash is used as the module suffix to find a module name that is unique in the design
        hash.insert(longname);
        while (true) {
            // Copy VHashSha512 just in case of hash collision
            VHashSha512 hashStrGen = hash;
            // Hex string must be a safe suffix for any symbol
            const string hashStr = hashStrGen.digestHex();
            for (string::size_type i = 1; i < hashStr.size(); ++i) {
                string newName = modp->origName();
                // Don't use '__' not to be encoded when this module is loaded later by Verilator
                if (newName.at(newName.size() - 1) != '_') newName += '_';
                newName += hashStr.substr(0, i);
                if (!moduleExists(newName)) {
                    m_longMap.emplace(longname, newName);
                    return newName;
                }
            }
            // Hash collision. maybe just v3error is practically enough
            hash.insert(V3Os::trueRandom(64));
        }
    }
    void replaceRefsRecurse(AstNode* const nodep, const AstClass* const oldClassp,
                            AstClass* const newClassp) {
        // Self references linked in the first pass of V3LinkDot.cpp should point to the default
        // instance.
        if (AstClassRefDType* const classRefp = VN_CAST(nodep, ClassRefDType)) {
            if (classRefp->classp() == oldClassp) classRefp->classp(newClassp);
        } else if (AstClassOrPackageRef* const classRefp = VN_CAST(nodep, ClassOrPackageRef)) {
            if (classRefp->classOrPackageSkipp() == oldClassp)
                classRefp->classOrPackagep(newClassp);
        } else if (AstTypedef* const typedefp = VN_CAST(nodep, Typedef)) {
            // Update typedefs that refer to the old class to point to the new class
            if (typedefp->subDTypep()) {
                if (AstClassRefDType* const classRefp
                    = VN_CAST(typedefp->subDTypep(), ClassRefDType)) {
                    if (classRefp->classp() == oldClassp) { classRefp->classp(newClassp); }
                }
            }
        } else if (AstNodeFTaskRef* const ftaskRefp = VN_CAST(nodep, NodeFTaskRef)) {
            // Also update FuncRef/TaskRef packagep to point to new class
            // This fixes static method calls through typedefs in parameterized classes
            if (ftaskRefp->classOrPackagep() == oldClassp) ftaskRefp->classOrPackagep(newClassp);
            // Also update taskp if it points to a function in the old class.
            // AstNodeFTask::classOrPackagep() (op1) holds a parse-time
            // Dot/ClassOrPackageRef for extern declarations, which is deleted
            // in LinkDot::moveExternFuncDecl before V3Param runs. For inline
            // class methods op1 is nullptr. So this should never match.
            if (AstNodeFTask* const oldTaskp = ftaskRefp->taskp()) {
                if (oldTaskp->classOrPackagep() == oldClassp) {
                    oldTaskp->v3fatalSrc(  // LCOV_EXCL_LINE
                        "FTask classOrPackagep unexpectedly matches old class "
                        << oldClassp->prettyNameQ());
                }
            }
        }

        if (nodep->op1p()) replaceRefsRecurse(nodep->op1p(), oldClassp, newClassp);
        if (nodep->op2p()) replaceRefsRecurse(nodep->op2p(), oldClassp, newClassp);
        if (nodep->op3p()) replaceRefsRecurse(nodep->op3p(), oldClassp, newClassp);
        if (nodep->op4p()) replaceRefsRecurse(nodep->op4p(), oldClassp, newClassp);
        if (nodep->nextp()) replaceRefsRecurse(nodep->nextp(), oldClassp, newClassp);
    }

    // Helper visitor to update VarXRefs to use variables from specialized interfaces.
    // When a module with interface ports is cloned and the port's interface is remapped
    // to a specialized version, VarXRefs that access members of the old interface need
    // to be updated to reference the corresponding members in the new interface.
    class VarXRefRelinkVisitor final : public VNVisitor {
        AstNodeModule* m_modp;  // The cloned module we're updating
        std::unordered_map<AstVar*, AstNodeModule*> m_varModuleMap;  // Cache var->module lookups

    public:
        explicit VarXRefRelinkVisitor(AstNodeModule* newModp)
            : m_modp{newModp} {
            iterate(newModp);
        }

    private:
        // Find which module a variable belongs to, using cache to avoid repeated backp() walks
        AstNodeModule* findVarModule(AstVar* varp) {
            const auto it = m_varModuleMap.find(varp);
            if (it != m_varModuleMap.end()) return it->second;
            AstNodeModule* varModp = nullptr;
            for (AstNode* np = varp; np; np = np->backp()) {
                if (AstNodeModule* const modp = VN_CAST(np, NodeModule)) {
                    varModp = modp;
                    break;
                }
            }
            m_varModuleMap[varp] = varModp;
            return varModp;
        }

        void visit(AstVarXRef* nodep) override {
            AstVar* const varp = nodep->varp();
            if (!varp) {
                iterateChildren(nodep);
                return;
            }

            // Get the dotted prefix (port name) from the VarXRef
            // dotted() format: "portname" or "portname.subpath" or empty
            const string& dotted = nodep->dotted();
            if (dotted.empty()) {
                iterateChildren(nodep);
                return;
            }

            const size_t dotPos = dotted.find('.');
            // Interface array ports are dotted as "name__BRA__..__KET__"; strip to the
            // declared name.
            const string portName = AstNode::nameNoArray(
                (dotPos == string::npos) ? dotted : dotted.substr(0, dotPos));
            if (portName.empty()) {
                iterateChildren(nodep);
                return;
            }

            // Find the interface port variable in the cloned module
            AstVar* portVarp = nullptr;
            for (AstNode* const stmtp : m_modp->stmtspList()) {
                if (AstVar* const varChkp = VN_CAST(stmtp, Var)) {
                    if (varChkp->name() == portName && varChkp->isIfaceRef()) {
                        portVarp = varChkp;
                        break;
                    }
                }
            }
            if (!portVarp) {
                iterateChildren(nodep);
                return;
            }

            // Get the interface module from the port's dtype
            AstIfaceRefDType* const irefp
                = VN_CAST(arraySubDTypeDeepp(portVarp->subDTypep()), IfaceRefDType);
            if (!irefp) {
                iterateChildren(nodep);
                return;
            }

            AstNodeModule* const newIfacep = irefp->ifaceViaCellp();
            if (!newIfacep) {
                iterateChildren(nodep);
                return;
            }

            // Find which module the variable currently belongs to (cached)
            AstNodeModule* const varModp = findVarModule(varp);

            // If variable is in a different module than the port's interface, remap it
            if (varModp && varModp != newIfacep) {
                for (AstNode* const stmtp : newIfacep->stmtspList()) {
                    if (AstVar* const newVarp = VN_CAST(stmtp, Var)) {
                        if (newVarp->name() == varp->name()) {
                            UINFO(9, "VarXRef relink " << varp->name() << " in " << varModp->name()
                                                       << " -> " << newIfacep->name());
                            nodep->varp(newVarp);
                            break;
                        }
                    }
                }
            }
            iterateChildren(nodep);
        }
        void visit(AstNode* nodep) override { iterateChildren(nodep); }
    };

    // Retarget the captured references in newModp to its specialized interfaces.
    void fixupCrossModuleRefDTypes(AstNodeModule* newModp) {
        if (!V3LinkDotIfaceCapture::enabled()) return;
        UINFO(9, "iface capture clone fixup: " << newModp->prettyNameQ());
        int fixedCount = 0;
        // References in a class nested in newModp (e.g. a covergroup) are included.
        newModp->foreach([&](AstRefDType* refp) {
            const VIfaceCaptureTag* const tagp = V3LinkDotIfaceCapture::captureTag(refp);
            if (!tagp) return;

            AstNodeModule* const correctModp
                = V3LinkDotIfaceCapture::followCellPathAt(refp, tagp->m_cellPath);
            UINFO(9, "  path fixup: " << refp << " cellPath='" << tagp->m_cellPath << "' -> "
                                      << (correctModp ? correctModp->name() : "<null>"));
            if (!correctModp || correctModp->dead()) return;
            if (correctModp->parameterizedTemplate()) return;

            bool fixed = false;
            if (refp->typedefp()) {
                if (AstTypedef* const newTdp = V3LinkDotIfaceCapture::findTypedefInModule(
                        correctModp, refp->typedefp()->name())) {
                    refp->typedefp(newTdp);
                    if (newTdp->subDTypep()) refp->refDTypep(newTdp->subDTypep());
                    fixed = true;
                }
            }
            if (!fixed && refp->refDTypep()) {
                if (AstNodeDType* const newDtp = V3LinkDotIfaceCapture::findDTypeInModule(
                        correctModp, refp->refDTypep()->name(), refp->refDTypep()->type())) {
                    refp->refDTypep(newDtp);
                    fixed = true;
                }
            }
            if (fixed) ++fixedCount;
        });
        V3Stats::addStatSum("IfaceCapture, Ledger fixups in V3Param", fixedCount);
    }

    // Clone a module, linking pins of references to its nested classes to the cloned formals
    static AstNodeModule* cloneModule(AstNodeModule* srcModp) {
        AstNodeModule* const newModp = srcModp->cloneTree(false);
        // AstPin retains links to formals across cloning, as pins of self references (recursive
        // modules and classes) keep linking to the source module. Pins of references to nested
        // classes, which cloning linked to the cloned nested classes, must instead link to the
        // cloned formals; relink them while clonep() is still valid. This includes the copy kept
        // in user3p, as specializations are later cloned from it.
        std::unordered_set<const AstNode*> newStmtps;
        for (AstNode* stmtp = newModp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            newStmtps.insert(stmtp);
        }
        newModp->foreach([&](AstPin* pinp) {
            const AstNode* const formalp
                = pinp->modVarp() ? static_cast<AstNode*>(pinp->modVarp()) : pinp->modPTypep();
            // Not linked if not found in an instance in a generate block, see V3LinkDot
            if (formalp && !newStmtps.count(formalp->clonep())) pinp->cloneRelinkGen();
        });
        return newModp;
    }

    // Clone srcModp as the specialization newname. A default clone (useDefaults) elaborates
    // the default parameters of srcModp, keeping its name and level.
    void deepCloneModule(AstNodeModule* srcModp, AstNode* ifErrorp, AstPin* paramsp,
                         const string& newname, const IfaceRefRefs& ifaceRefRefs,
                         bool useDefaults) {
        // Deep clone of new module
        // Note all module internal variables will be re-linked to the new modules by clone
        // However links outside the module (like on the upper cells) will not.
        AstNodeModule* const newModp
            = cloneModule(srcModp->user3p() ? VN_AS(srcModp->user3p(), NodeModule) : srcModp);
        // Types of a default clone, for references V3Width linked to srcModp's (see
        // retargetToDefaultClones), while clonep() is valid
        if (useDefaults) {
            srcModp->foreach([&](AstNode* np) {
                if (!VN_IS(np, NodeDType) && !VN_IS(np, Typedef)) return;
                // Cloned from the copy keepOriginal kept, if any
                AstNode* fromp = np;
                if (srcModp->user3p()) {
                    const auto it = m_originalTypes.find(np);
                    if (it == m_originalTypes.end()) return;
                    fromp = it->second;
                }
                if (AstNode* const clonep = fromp->clonep()) {
                    m_defaultCloneTypes.emplace(np, clonep);
                }
            });
        }
        // References to an interface itself are specialized from srcModp, as their pins keep
        // srcModp's formals; specializing them from this clone would nest clones without bound
        if (AstIface* const newIfacep = VN_CAST(newModp, Iface)) {
            newIfacep->foreach([&](AstIfaceRefDType* refp) {
                if (refp->ifacep() == newIfacep) refp->ifacep(VN_AS(srcModp, Iface));
            });
        }

        // Cloned from a template, which also suppresses width errors on it in widthParamsEdit.
        srcModp->parameterizedTemplate(true);
        // The clone is a specialized instance, not a template, so clear the flag it
        // inherited from srcModp
        newModp->parameterizedTemplate(false);

        m_cloneSources.emplace(newModp, srcModp);
        newModp->name(newname);
        newModp->user2(false);  // We need to re-recurse this module once changed
        newModp->recursive(false);
        newModp->recursiveClone(false);
        newModp->hasGParam(false);
        // Recursion may need level cleanups
        if (!useDefaults && newModp->level() <= m_modp->level()) {
            newModp->level(m_modp->level() + 1);
        }
        if ((newModp->level() - srcModp->level()) >= (v3Global.opt.moduleRecursionDepth() - 2)) {
            ifErrorp->v3error("Exceeded maximum --module-recursion-depth of "
                              << v3Global.opt.moduleRecursionDepth());
            // Not yet linked into the tree, so no search passed it, see m_scopeCache
            VL_DO_DANGLING(newModp->deleteTree(), newModp);
            // The instance tree cannot be completed, so elaborating further is pointless
            V3Error::abortIfErrors();
        }

        if (AstClass* const newClassp = VN_CAST(newModp, Class)) {
            AstClass* const srcClassp = VN_AS(srcModp, Class);
            replaceRefsRecurse(newModp->stmtsp(), newClassp, srcClassp);
            // A specialization of the class itself named in its base classes keeps the pins of
            // srcModp's formals; specializing it from this clone would nest clones without
            // bound. A reference without parameters names this specialization (IEEE 1800-2023
            // 8.25.1), so stays.
            for (AstClassExtends* const extendsp : newClassp->extendspList()) {
                extendsp->foreach([&](AstClassRefDType* refp) {
                    if (refp->classp() == newClassp && refp->paramsp()) refp->classp(srcClassp);
                });
                extendsp->foreach([&](AstClassOrPackageRef* refp) {
                    if (refp->classOrPackageSkipp() == newClassp && refp->paramsp()) {
                        refp->classOrPackagep(srcClassp);
                    }
                });
            }
        }

        // Keep tree sorted by level. Note: Different parameterizations of the same recursive
        // module end up with the same level, which we will need to fix up at the end, as we do not
        // know up front how recursive modules are expanded, and a later expansion might re-use an
        // earlier expansion (see t_recursive_module_bug_2). The search jumps over modules a
        // previous search of the same or a smaller level passed (see m_insertJumps), and each
        // module it passes then jumps to the new clone. A default clone has the level of
        // srcModp, so goes right after it, inside any jump passing srcModp.
        const int level = newModp->level();
        AstNodeModule* insertp = srcModp;
        std::vector<AstNodeModule*> passedps;  // Modules the search passed or jumped from
        while (!useDefaults) {
            passedps.push_back(insertp);
            ++m_statInsertSteps;
            const auto jumpsIt = m_insertJumps.find(insertp);
            if (jumpsIt != m_insertJumps.end()) {
                const auto it = jumpsIt->second.upper_bound(level);
                if (it != jumpsIt->second.begin()) {
                    insertp = std::prev(it)->second;
                    continue;
                }
            }
            AstNodeModule* const nextp = VN_CAST(insertp->nextp(), NodeModule);
            if (!nextp || nextp->level() > level) break;
            insertp = nextp;
        }
        insertp->addNextHere(newModp);
        for (AstNodeModule* const modp : passedps) { m_insertJumps[modp][level] = newModp; }
        ++m_statSpecializations;

        m_allModuleNames.insert(newname);
        const auto pair = m_modNameMap.emplace(modKey(srcModp, newname), ModInfo{newModp});
        UASSERT_OBJ(pair.second, newModp, "Module flavor made twice");
        CloneMap* const clonemapp = &(pair.first->second.m_cloneMap);
        UINFO(4, "     De-parameterize to new: " << newModp);

        // Grab all I/O so we can remap our pins later
        // Note we allow multiple users of a parameterized model,
        // thus we need to stash this info.
        collectPins(clonemapp, newModp, srcModp->user3p());
        // Check if any parameter pins reference variables outside the cloned interface.
        // This is O(n) but acceptable since parameter pin lists are typically small (<10 pins).
        bool needRelinkByName = false;
        if (paramsp) {
            for (AstPin* const pinp : VNList<AstPin>{paramsp}) {
                if (pinp->modVarp() && clonemapp->find(pinp->modVarp()) == clonemapp->end()) {
                    needRelinkByName = true;
                    break;
                }
            }
        }
        if (needRelinkByName) {
            relinkPinsByName(paramsp, newModp);
        } else {
            relinkPins(clonemapp, paramsp);
        }

        // Fix any interface references
        for (auto it = ifaceRefRefs.cbegin(); it != ifaceRefRefs.cend(); ++it) {
            const AstIfaceRefDType* const portIrefp = it->first;
            AstIface* const pinIfacep = it->second;
            // Cloned from the copy keepOriginal kept, if any
            const AstIfaceRefDType* const srcIrefp
                = portIrefp->user3p() ? VN_AS(portIrefp->user3p(), IfaceRefDType) : portIrefp;
            AstIfaceRefDType* const cloneIrefp = srcIrefp->clonep();
            UINFO(8, "     IfaceOld " << portIrefp);
            UINFO(8, "     IfaceTo  " << pinIfacep);
            UASSERT_OBJ(cloneIrefp, portIrefp, "parameter clone didn't hit AstIfaceRefDType");
            UINFO(8, "     IfaceClo " << cloneIrefp);
            cloneIrefp->ifacep(pinIfacep);
            // The connected instance, not the port's parameters, now selects the interface
            if (cloneIrefp->paramsp()) {
                m_deleter.pushDeletep(cloneIrefp->paramsp()->unlinkFrBackWithNext());
            }
            UINFO(8, "     IfaceNew " << cloneIrefp);
        }

        // Fix VarXRefs that reference variables in old interfaces.
        // Now that interface port dtypes have been updated above, we can use them
        // to find the correct interface for each VarXRef.
        if (!ifaceRefRefs.empty()) { VarXRefRelinkVisitor{newModp}; }

        // Fix cross-module REFDTYPE pointers in newModp.
        UASSERT_OBJ(newModp, srcModp, "newModp null before hierarchy fixup");
        fixupCrossModuleRefDTypes(newModp);

        // Assign parameters to the constants specified
        // DOES clone() so must be finished with module clonep() before here
        for (AstPin* const pinp : VNList<AstPin>{paramsp}) {
            if (pinp->exprp()) {
                if (AstVar* const modvarp = pinp->modVarp()) {
                    AstNode* const newp = pinp->exprp();  // Const or ConsArray
                    AstConst* const exprp = VN_CAST(newp, Const);
                    AstConst* const origp = VN_CAST(modvarp->valuep(), Const);
                    // An untyped parameter takes the type of its value
                    const bool overridden
                        = !(origp && exprp && ParameterizedHierBlocks::areSame(exprp, origp)
                            && (!modvarp->untypedParam() || exprp->sameValueType(origp)));
                    // Remove any existing parameter
                    if (modvarp->valuep()) modvarp->valuep()->unlinkFrBack()->deleteTree();
                    // Set this parameter to value requested by cell
                    UINFO(9, "       set param " << modvarp << " = " << newp);
                    modvarp->valuep(newp->cloneTree(false));
                    modvarp->overriddenParam(overridden);
                } else if (AstParamTypeDType* const modptp = pinp->modPTypep()) {
                    AstNodeDType* const dtypep = VN_AS(pinp->exprp(), NodeDType);
                    UASSERT_OBJ(dtypep, pinp, "unlinked param dtype");
                    if (modptp->childDTypep()) modptp->childDTypep()->unlinkFrBack()->deleteTree();
                    // Set this parameter to value requested by cell
                    modptp->childDTypep(dtypep->cloneTree(false));
                    // Later V3LinkDot will convert the ParamDType to a Typedef
                    // Not done here as may be localparams, etc, that also need conversion
                }
            }
        }
        genericInterfaceVarSetup(paramsp, newModp);
    }
    const ModInfo* moduleFindOrClone(AstNodeModule* srcModp, AstNode* ifErrorp, AstPin* paramsp,
                                     const string& newname, const IfaceRefRefs& ifaceRefRefs,
                                     bool useDefaults = false) {
        // Already made this flavor?
        auto it = m_modNameMap.find(modKey(srcModp, newname));
        if (it != m_modNameMap.end()) {
            UINFO(4, "     De-parameterize to prev: " << it->second.m_modp);
        } else {
            deepCloneModule(srcModp, ifErrorp, paramsp, newname, ifaceRefRefs, useDefaults);
            it = m_modNameMap.find(modKey(srcModp, newname));
            UASSERT(it != m_modNameMap.end(), "should find just-made module");
        }
        const ModInfo* const modInfop = &(it->second);
        return modInfop;
    }
    // Return the clone elaborating the default parameters of 'srcModp'. A request is keyed by
    // the definition's name, which the clone keeps.
    AstNodeModule* defaultClone(AstNodeModule* srcModp) {
        return moduleFindOrClone(srcModp, srcModp, nullptr, srcModp->name(), {}, true)->m_modp;
    }

    void convertToStringp(AstNode* nodep) {
        // Should be called on values of parameters of type string to convert them
        // to properly typed string constants.
        // Has no effect if the value is not a string constant.
        AstConst* const constp = VN_CAST(nodep, Const);
        // Check if it wasn't already converted
        if (constp && !constp->num().isString()) {
            constp->replaceWith(
                new AstConst{constp->fileline(), AstConst::String{}, constp->num().toString()});
            VL_DO_DANGLING(constp->deleteTree(), constp);
        }
    }

    // Fold a param/lparam member's value to a Const in place.  Resolves any
    // class::member Dots in the value first (including those buried behind
    // VarRefs to sibling lparams that are not yet const, e.g. `one = base`
    // where `base = inner_a::v`), resolving siblings deepest-first so the
    // whole chain constifies.  `inProgress` guards against reference cycles.
    void constifyMemberValue(AstVar* varp, std::set<AstVar*>& inProgress) {
        if (!varp->valuep() || VN_IS(varp->valuep(), Const)) return;
        if (!inProgress.insert(varp).second) {
            // Re-entered while still resolving varp: its value transitively
            // references itself.  Report and replace the value with a Const, as
            // otherwise the unresolved Dot reaches V3Width as an untyped node.
            varp->v3error("Variable's initial value is circular: " << varp->prettyNameQ());
            varp->valuep()->unlinkFrBack()->deleteTree();
            varp->valuep(new AstConst{varp->fileline(), AstConst::Signed32{}, 0});
            return;
        }
        // First resolve sibling lparams this value references, so their Dots
        // are folded before we inline them here.
        std::set<AstVar*> siblings;
        varp->valuep()->foreach([&](const AstVarRef* refp) {
            AstVar* const refVarp = refp->varp();
            if (refVarp && refVarp->isParam() && refVarp->valuep()
                && !VN_IS(refVarp->valuep(), Const)) {
                siblings.insert(refVarp);
            }
        });
        for (AstVar* const sibp : siblings) constifyMemberValue(sibp, inProgress);
        // Resolve class-scoped references and any member selections they expose.
        resolveDeferredDotsReachableFrom(varp->valuep(), m_modp);
        V3Const::constifyParamsEdit(varp);
        cleanTwoStateParamValue(varp);
        inProgress.erase(varp);
    }

    // Return the member name on a deferred Dot RHS, including a selected member.
    static AstParseRef* memberParseRef(AstNode* nodep) {
        if (AstParseRef* const refp = VN_CAST(nodep, ParseRef)) return refp;
        AstNodePreSel* const selp = VN_CAST(nodep, NodePreSel);
        return selp ? VN_CAST(selp->fromp(), ParseRef) : nullptr;
    }

    // Replace a deferred Dot with valuep, preserving any select on the member name.
    // Defer deleting the Dot, as m_cellps in ParamVisitor may still contain its class reference.
    void replaceMemberDot(AstDot* dotp, AstParseRef* memberRefp, AstNodeExpr* valuep) {
        if (memberRefp == dotp->rhsp()) {
            dotp->replaceWith(valuep);
        } else {
            memberRefp->replaceWith(valuep);
            VL_DO_DANGLING(memberRefp->deleteTree(), memberRefp);
            dotp->replaceWith(dotp->rhsp()->unlinkFrBack());
        }
        VL_DO_DANGLING(m_deleter.pushDeletep(dotp), dotp);
    }

    // True for an expression produced while lowering a deferred struct-member chain.
    static bool isDeferredMemberBase(const AstNodeExpr* nodep) {
        if (VN_IS(nodep, MemberRef)) return true;
        if (const AstNodePreSel* const selp = VN_CAST(nodep, NodePreSel)) {
            const AstNodeDType* const fromDTypep = selp->fromp()->dtypep();
            const AstNodeArrayDType* const arrayDTypep
                = fromDTypep ? VN_CAST(fromDTypep->skipRefOrNullp(), NodeArrayDType) : nullptr;
            if (arrayDTypep) {
                const AstNodeDType* const elemDTypep = arrayDTypep->subDTypep();
                return elemDTypep && VN_IS(elemDTypep->skipRefOrNullp(), NodeUOrStructDType);
            }
            return isDeferredMemberBase(selp->fromp());
        }
        const AstNodeDType* const dtypep = nodep->dtypep();
        return dtypep && VN_IS(dtypep->skipRefOrNullp(), NodeUOrStructDType);
    }

    // Lower a Dot exposed after its inner class::member reference was substituted.
    void resolveMemberDot(AstDot* dotp) {
        AstNodeExpr* const lhsp = VN_CAST(dotp->lhsp(), NodeExpr);
        AstParseRef* const memberRefp = memberParseRef(dotp->rhsp());
        if (!lhsp || !memberRefp || !isDeferredMemberBase(lhsp)) return;
        AstMemberRef* const newp = new AstMemberRef{memberRefp->fileline(), lhsp->unlinkFrBack(),
                                                    VFlagChildDType{}, memberRefp->name()};
        replaceMemberDot(dotp, memberRefp, newp);
    }

    // Link refp to memberp, if a type, declared in memberClassp
    static void linkClassType(AstRefDType* refp, AstNode* memberp, AstClass* memberClassp) {
        if (AstParamTypeDType* const typep = VN_CAST(memberp, ParamTypeDType)) {
            refp->refDTypep(typep);
            refp->classOrPackagep(memberClassp);
        } else if (AstTypedef* const typedefp = VN_CAST(memberp, Typedef)) {
            refp->typedefp(typedefp);
        }
    }

    // Helper to resolve DOT to RefDType for class type references.
    // If the class is parameterized and not yet specialized, specialize it first.
    // This handles cases like: iface #(param_class#(value)::typedef_name)
    void resolveDotToTypedef(AstNode* exprp) {
        AstDot* const dotp = VN_CAST(exprp, Dot);
        if (!dotp) return;
        UINFO(9, "Resolve deferred Dot: " << dotp);
        AstClassOrPackageRef* const classRefp = VN_CAST(dotp->lhsp(), ClassOrPackageRef);
        if (!classRefp) {
            resolveMemberDot(dotp);
            return;
        }
        AstParseRef* const parseRefp = memberParseRef(dotp->rhsp());
        AstFuncRef* const funcRefp = VN_CAST(dotp->rhsp(), FuncRef);
        if (!parseRefp && !funcRefp) return;

        AstClass* lhsClassp = VN_CAST(classRefp->classOrPackageSkipp(), Class);

        // Specialize parameterized class through type parameter indirection (#7000)
        AstParamTypeDType* const paramTypep
            = VN_CAST(classRefp->classOrPackageNodep(), ParamTypeDType);
        if (paramTypep && classRefp->paramsp()) {
            reportTypeParamParams(classRefp);
            // Replace the reference so later passes do not report it again
            dotp->replaceWith(new AstConst{dotp->fileline(), AstConst::Signed32{}, 0});
            VL_DO_DANGLING(m_deleter.pushDeletep(dotp), dotp);
            return;
        }
        if (paramTypep) {
            AstNodeDType* const dtypep = paramTypep->subDTypep();
            AstClassRefDType* const classRefDTypep
                = dtypep ? VN_CAST(dtypep->skipRefOrNullp(), ClassRefDType) : nullptr;
            if (classRefDTypep) {
                AstClass* const srcClassp = classRefDTypep->classp();
                if (srcClassp && srcClassp->hasGParam() && classRefDTypep->paramsp()) {
                    if (lhsClassp == srcClassp || !lhsClassp) {
                        classRefDeparam(classRefDTypep, srcClassp);
                        lhsClassp = classRefDTypep->classp();
                    }
                }
            }
        }

        if (classRefp->paramsp()) {
            AstClass* const srcClassp = VN_CAST(classRefp->classOrPackageNodep(), Class);
            if (srcClassp && srcClassp->hasGParam()) {
                if (lhsClassp == srcClassp || !lhsClassp) {
                    classRefDeparam(classRefp, srcClassp);
                    lhsClassp = VN_CAST(classRefp->classOrPackageSkipp(), Class);
                }
            }
        }
        // Typedef-aliased paramed class (e.g., typedef C#(7) my_c; my_c::b).
        if (AstClassRefDType* const crp = classRefDTypeOfNode(classRefp->classOrPackageNodep())) {
            if (AstClass* const srcClassp = crp->classp()) {
                if (srcClassp->hasGParam() && crp->paramsp()) {
                    classRefDeparam(crp, srcClassp);
                    if (AstClass* const newClassp = crp->classp()) lhsClassp = newClassp;
                }
            }
        }
        if (!lhsClassp) return;

        AstClass* memberClassp = nullptr;
        const string& memberName = parseRefp ? parseRefp->name() : funcRefp->name();
        AstNode* const memberp = findClassMember(lhsClassp, memberName, memberClassp /*ref*/);
        UINFO(9, "Resolve deferred class member: " << memberName << " -> " << memberp);
        AstFunc* const funcp = VN_CAST(memberp, Func);
        if (funcRefp || (funcp && parseRefp == dotp->rhsp())) {
            // Static method call 'Cls#(...)::f(...)' (IEEE 1800-2023 13.4.3), maybe without
            // parentheses (13.5.5), linked as V3LinkDot links a static method call of an
            // unparameterized class
            if (!funcp || !funcp->isStatic()) return;
            AstFuncRef* const refp
                = funcRefp ? funcRefp->unlinkFrBack()
                           : new AstFuncRef{parseRefp->fileline(), parseRefp->name()};
            refp->taskp(funcp);
            refp->classOrPackagep(memberClassp);
            refp->superReference(true);
            dotp->replaceWith(refp);
            // m_cellps in ParamVisitor may still contain the class reference
            VL_DO_DANGLING(m_deleter.pushDeletep(dotp), dotp);
        } else if (VN_IS(memberp, ParamTypeDType) || VN_IS(memberp, Typedef)) {
            if (parseRefp != dotp->rhsp()) return;
            AstRefDType* const refp = new AstRefDType{dotp->fileline(), parseRefp->name()};
            linkClassType(refp, memberp, memberClassp);
            dotp->replaceWith(refp);
            VL_DO_DANGLING(m_deleter.pushDeletep(dotp), dotp);
        } else if (AstVar* const varp = VN_CAST(memberp, Var)) {
            substituteParamMember(dotp, parseRefp, varp);
        }
    }

    // Substitute a class param/lparam member's constant value for dotp. The
    // reverse-order deferred-Dot walk lowers any outer fields to MemberRefs.
    void substituteParamMember(AstDot* const dotp, AstParseRef* const memberRefp,
                               AstVar* const varp) {
        if (!varp->isParam() || !varp->valuep()) return;
        if (!VN_IS(varp->valuep(), Const)) {
            std::set<AstVar*> inProgress;
            constifyMemberValue(varp, inProgress);
        }
        AstConst* const constp = VN_CAST(varp->valuep(), Const);
        if (!constp) return;
        AstConst* const newp = constp->cloneTree(false);
        newp->dtypep(varp->subDTypep());
        replaceMemberDot(dotp, memberRefp, newp);
    }

    // Resolve one class-scoped RefDType. The generic deferred walk finds these
    // through every dtype wrapper and follows out-of-tree typedef references.
    void resolveParamClassRefDType(AstRefDType* refp) {
        if (refp->typedefp() || refp->refDTypep()) return;

        AstClassOrPackageRef* const classRefp
            = VN_CAST(refp->classOrPackageOpp(), ClassOrPackageRef);
        if (!classRefp) return;

        AstClass* srcClassp = VN_CAST(classRefp->classOrPackageNodep(), Class);
        if (srcClassp && srcClassp->hasGParam()) {
            classRefDeparam(classRefp, srcClassp);
            return;
        }

        // Follow typedef chain to find the underlying ClassRefDType
        AstNode* targetp = classRefp->classOrPackageNodep();
        while (const AstTypedef* const tdefp = VN_CAST(targetp, Typedef))
            targetp = tdefp->subDTypep();
        if (AstNodeDType* const dtargetp = VN_CAST(targetp, NodeDType))
            targetp = dtargetp->skipRefOrNullp();
        if (!targetp) return;
        AstClassRefDType* const classRefDTypep = VN_CAST(targetp, ClassRefDType);
        if (!classRefDTypep) return;
        srcClassp = classRefDTypep->classp();
        if (!srcClassp) return;

        AstClass* newClassp = srcClassp;
        if (srcClassp->hasGParam()) {
            classRefDeparam(classRefDTypep, srcClassp);
            newClassp = classRefDTypep->classp();
        }
        linkClassMemberType(refp, newClassp);
    }

    // Link refp to the type it names in classp or a class it extends
    void linkClassMemberType(AstRefDType* refp, AstClass* classp) {
        AstClass* memberClassp = nullptr;
        AstNode* const memberp = findClassMember(classp, refp->name(), memberClassp /*ref*/);
        linkClassType(refp, memberp, memberClassp);
        if (refp->typedefp()) refp->classOrPackagep(memberClassp);
    }

    // True if a type parameter's default references another type parameter of its module
    static bool defaultReferencesParamType(const AstParamTypeDType* paramTypep,
                                           const AstNodeModule* modp) {
        return paramTypep->exists([modp](const AstRefDType* refp) {
            const AstParamTypeDType* const refParamp = VN_CAST(refp->refDTypep(), ParamTypeDType);
            return refParamp && refParamp->aboveLoopp() == modp;
        });
    }

    // True if a type parameter's default names a declaration, so may differ between
    // specializations
    static bool defaultNamesDecls(const AstParamTypeDType* paramTypep) {
        return paramTypep->exists(
            [](const AstNode* np) { return VN_IS(np, RefDType) || VN_IS(np, VarRef); });
    }
    // True if a type parameter's default references another parameter of its module, a value or
    // a type parameter, so that its value may differ between specializations
    static bool defaultReadsParams(const AstParamTypeDType* paramTypep,
                                   const AstNodeModule* modp) {
        return paramTypep->exists([paramTypep, modp](const AstNode* np) {
            const AstNode* paramp = nullptr;
            if (const AstRefDType* const refp = VN_CAST(np, RefDType)) paramp = refp->refDTypep();
            if (const AstVarRef* const refp = VN_CAST(np, VarRef)) paramp = refp->varp();
            if (!paramp || paramp == paramTypep || paramp->aboveLoopp() != modp) return false;
            if (const AstParamTypeDType* const typep = VN_CAST(paramp, ParamTypeDType)) {
                return typep->isGParam();
            }
            const AstVar* const varp = VN_CAST(paramp, Var);
            return varp && varp->isGParam();
        });
    }

    // The value of each parameter of the class 'refp' names, by name: of the specialization it
    // names, or given by its pins, else the template's default; false if one is not known here.
    // Values made here are added to tempsr, for the caller to delete.
    bool classParamValues(AstClassRefDType* refp,
                          std::unordered_map<std::string, AstNode*>& valuesr,
                          std::vector<AstNode*>& tempsr) {
        AstClass* const classp = refp->classp();
        if (!classp) return false;
        if (!classp->hasGParam()) {  // A specialization, or a class without parameters
            for (AstNode* const stmtp : classp->memberspList()) {
                if (AstVar* const varp = VN_CAST(stmtp, Var)) {
                    if (varp->isGParam()) valuesr[varp->name()] = varp->valuep();
                } else if (AstParamTypeDType* const typep = VN_CAST(stmtp, ParamTypeDType)) {
                    if (typep->isGParam()) valuesr[typep->name()] = typep->subDTypep();
                }
            }
            return true;
        }
        for (AstPin* pinp = refp->paramsp(); pinp; pinp = VN_AS(pinp->nextp(), Pin)) {
            if (!pinp->exprp()) continue;
            if (pinp->modPTypep()) {
                valuesr[pinp->modPTypep()->name()] = pinp->exprp();
            } else if (pinp->modVarp()) {
                // A copy, folded as the pin will be
                AstPin* const clonep = pinp->cloneTree(false);
                tempsr.push_back(clonep);
                V3Const::constifyParamsEdit(clonep->exprp());
                valuesr[pinp->modVarp()->name()] = clonep->exprp();
            }
        }
        for (AstNode* const stmtp : classp->memberspList()) {
            if (AstVar* const varp = VN_CAST(stmtp, Var)) {
                if (!varp->isGParam() || valuesr.count(varp->name())) continue;
                if (!VN_IS(varp->valuep(), Const)) return false;
                valuesr[varp->name()] = varp->valuep();
            } else if (AstParamTypeDType* const typep = VN_CAST(stmtp, ParamTypeDType)) {
                if (!typep->isGParam() || valuesr.count(typep->name())) continue;
                // A default reading other parameters has the values the pins give them
                if (defaultReadsParams(typep, classp)) return false;
                valuesr[typep->name()] = typep->subDTypep();
            }
        }
        return true;
    }

    // Whether the types 'ap' and 'bp', class references or not, are the same: 1 if so, 0 if
    // not, -1 if not known here. The classes are compared by the values of their parameters,
    // so that the comparison makes no specialization (whose statics would be initialized).
    int sameParamType(AstNode* ap, AstNode* bp) {
        AstNodeDType* const aTypep = VN_CAST(ap, NodeDType);
        AstNodeDType* const bTypep = VN_CAST(bp, NodeDType);
        if (!aTypep || !bTypep) return -1;
        AstNodeDType* const aSkipp = aTypep->skipRefOrNullp();
        AstNodeDType* const bSkipp = bTypep->skipRefOrNullp();
        if (!aSkipp || !bSkipp) return -1;
        AstClassRefDType* const aRefp = VN_CAST(aSkipp, ClassRefDType);
        AstClassRefDType* const bRefp = VN_CAST(bSkipp, ClassRefDType);
        if (!aRefp || !bRefp) {
            if (aRefp || bRefp) return 0;
            return aSkipp->similarDType(bSkipp) ? 1 : -1;
        }
        if (!aRefp->classp() || !bRefp->classp()) return -1;
        // Of the same template: a specialization is made next to its template, so has its
        // name and scope, as classes of one name in different scopes do not
        if (aRefp->classp()->origName() != bRefp->classp()->origName()
            || aRefp->classp()->aboveLoopp() != bRefp->classp()->aboveLoopp()) {
            return 0;
        }
        if (aRefp->classp() == bRefp->classp() && !aRefp->paramsp() && !bRefp->paramsp()) {
            return 1;
        }
        std::unordered_map<std::string, AstNode*> aValues;
        std::unordered_map<std::string, AstNode*> bValues;
        std::vector<AstNode*> temps;
        int result = -1;
        if (classParamValues(aRefp, aValues, temps) && classParamValues(bRefp, bValues, temps)
            && aValues.size() == bValues.size()) {
            result = 1;
            for (const auto& aValue : aValues) {
                const auto it = bValues.find(aValue.first);
                AstNode* const aValuep = aValue.second;
                AstNode* const bValuep = it == bValues.end() ? nullptr : it->second;
                int same = -1;
                const AstConst* const aConstp = VN_CAST(aValuep, Const);
                const AstConst* const bConstp = VN_CAST(bValuep, Const);
                if (aConstp && bConstp) {
                    const V3Number& aNum = aConstp->num();
                    const V3Number& bNum = bConstp->num();
                    const bool sameWidth = aConstp->width() == bConstp->width();
                    if (aNum.isOpaque() || bNum.isOpaque() || aNum.isFourState()
                        || bNum.isFourState()) {
                        // x and z name other specializations than 0 and 1
                        same = !sameWidth ? -1 : aNum.isCaseEq(bNum) ? 1 : 0;
                    } else if (aConstp->width() <= VL_QUADSIZE
                               && bConstp->width() <= VL_QUADSIZE) {
                        // Equal values name a specialization however wide written; unequal
                        // ones may be the same value once widthed to the parameter
                        same = aConstp->toUQuad() == bConstp->toUQuad() ? 1 : sameWidth ? 0 : -1;
                    }
                } else if (bValuep && VN_IS(aValuep, NodeDType)) {
                    same = sameParamType(aValuep, bValuep);
                }
                // A value known to differ decides, whatever the order of the others
                if (same == 0) {
                    result = 0;
                    break;
                }
                if (same < 0) result = -1;
            }
        }
        for (AstNode* const tempp : temps) VL_DO_DANGLING(tempp->deleteTree(), tempp);
        return result;
    }

    // Whether a type pin's type 'exprp' is the default of its parameter 'paramTypep' of
    // 'srcModp', as the default reads the values the cell's pins 'paramsp' give the other
    // parameters (IEEE 1800-2023 6.20.1): 1 if so, 0 if not, -1 if not known here, as when a
    // parameter it reads has no pin
    int pinIsDependentDefault(AstNodeDType* exprp, AstParamTypeDType* paramTypep, AstPin* paramsp,
                              const AstNodeModule* srcModp) {
        const AstRequireDType* const reqDtp = VN_CAST(paramTypep->getChildDTypep(), RequireDType);
        if (!reqDtp || !reqDtp->subDTypep()) return -1;
        // Each parameter of the module, with the pin giving its value (nullptr if none)
        std::unordered_map<const AstNode*, AstPin*> paramPins;
        for (AstNode* stmtp = srcModp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            const AstParamTypeDType* const typep = VN_CAST(stmtp, ParamTypeDType);
            const AstVar* const varp = VN_CAST(stmtp, Var);
            if ((typep && typep->isGParam()) || (varp && varp->isGParam())) {
                paramPins.emplace(stmtp, nullptr);
            }
        }
        for (AstPin* pinp = paramsp; pinp; pinp = VN_AS(pinp->nextp(), Pin)) {
            const AstNode* const paramp = pinp->modPTypep()
                                              ? static_cast<const AstNode*>(pinp->modPTypep())
                                              : pinp->modVarp();
            const auto it = paramPins.find(paramp);
            if (it != paramPins.end() && pinp->exprp()) it->second = pinp;
        }
        AstPin* const defaultPinp = newDefaultTypePinp(reqDtp->subDTypep(), 0, paramPins);
        if (!defaultPinp) return -1;
        AstNodeDType* const defaultp = VN_AS(defaultPinp->exprp(), NodeDType);
        int result = -1;
        if (VN_IS(defaultp->skipRefOrNullp(), ClassRefDType)
            || VN_IS(exprp->skipRefOrNullp(), ClassRefDType)) {
            result = sameParamType(defaultp, exprp);
        } else {
            V3Width::widthParamsEdit(VN_AS(defaultPinp->exprp(), NodeDType));
            V3Const::constifyParamsEdit(defaultPinp->exprp());
            if (const AstNodeDType* const typep
                = VN_AS(defaultPinp->exprp(), NodeDType)->skipRefToNonRefp()) {
                result = exprp->matchingDType(typep);
            }
        }
        VL_DO_DANGLING(defaultPinp->deleteTree(), defaultPinp);
        return result;
    }

    // True if a type parameter's default names a declaration of its module, as another parameter
    // or a typedef, so may be another type where other parameters are given
    static bool defaultNamesModuleDecl(const AstParamTypeDType* paramTypep,
                                       const AstNodeModule* modp) {
        return paramTypep->exists([paramTypep, modp](const AstNode* np) {
            const AstNode* declp = nullptr;
            if (const AstRefDType* const refp = VN_CAST(np, RefDType)) {
                declp = refp->typedefp() ? static_cast<const AstNode*>(refp->typedefp())
                                         : refp->refDTypep();
            } else if (const AstVarRef* const refp = VN_CAST(np, VarRef)) {
                declp = refp->varp();
            }
            return declp && declp != paramTypep && declp->aboveLoopp() == modp;
        });
    }
    // True if a cell gives a parameter other than the one of pin 'pinp' a value other than its
    // default, or one not known to be its default. Parameter lists are short, so this scan for
    // each pin is cheap.
    bool givesOtherParamOtherValue(const AstNodeModule* srcModp, const AstPin* paramsp,
                                   const AstPin* pinp) const {
        for (const AstPin* otherp = paramsp; otherp; otherp = VN_AS(otherp->nextp(), Pin)) {
            if (otherp == pinp || !otherp->exprp()) continue;
            if (AstParamTypeDType* const typep = otherp->modPTypep()) {
                const AstNodeDType* const givenp = VN_CAST(otherp->exprp(), NodeDType);
                const AstNodeDType* const defaultp
                    = defaultCloneParamp(srcModp, typep)->skipRefToNonRefp();
                if (!givenp || !givenp->skipRefToNonRefp() || !defaultp
                    || !givenp->skipRefToNonRefp()->matchingDType(defaultp)) {
                    return true;
                }
            } else if (AstVar* const varp = otherp->modVarp()) {
                const AstConst* const givenp = VN_CAST(otherp->exprp(), Const);
                const AstConst* const defaultp = VN_CAST(foldedValuep(srcModp, varp), Const);
                if (!givenp || !defaultp || !givenp->num().isCaseEq(defaultp->num())) return true;
            }
        }
        return false;
    }

    // Check if exprp's class matches origp's class after deparameterization.
    // Handles both the simple case (user4p link to the default clone) and the
    // nested case where the default's inner class has non-default sub-parameters
    // (e.g., uvm_sequence#(uvm_reg_item) where uvm_reg_item != default uvm_sequence_item).
    bool classTypeMatchesDefaultClone(const AstNodeDType* exprp, const AstNodeDType* origp) {
        exprp = exprp->skipRefp();
        origp = origp->skipRefp();
        const auto* const exprClassRefp = VN_CAST(exprp, ClassRefDType);
        const auto* const origClassRefp = VN_CAST(origp, ClassRefDType);
        if (!exprClassRefp || !origClassRefp) return false;
        // Fast path: the template's default clone, if the value is deparameterized, as else its
        // class is the template, whatever its parameters
        const AstNodeModule* const defaultClonep
            = VN_CAST(origClassRefp->classp()->user4p(), Class);
        if (defaultClonep && !exprClassRefp->paramsp()
            && defaultClonep == exprClassRefp->classp()) {
            return true;
        }
        // Slow path: deparameterize the default type and compare the result.
        // Different templates can never match; use origName() because exprp's
        // class may already be a specialization (clone) of the template.
        if (!origClassRefp->classp()->hasGParam()) return false;
        if (origClassRefp->classp()->origName() != exprClassRefp->classp()->origName())
            return false;
        // Prevent re-entry when classRefDeparam recurses through cellPinCleanup.
        if (!m_defaultCloneInProgress.insert(origClassRefp->classp()).second) return false;
        // const_cast safe: cloneTree doesn't modify the source
        AstClassRefDType* const origClonep = static_cast<AstClassRefDType*>(
            const_cast<AstClassRefDType*>(origClassRefp)->cloneTree(false));
        AstNodeModule* const resolvedModp = classRefDeparam(origClonep, origClassRefp->classp());
        // The value too, if not yet deparameterized, as its class is then the template whatever
        // its parameters
        AstClassRefDType* const exprClonep
            = exprClassRefp->paramsp()
                  ? const_cast<AstClassRefDType*>(exprClassRefp)->cloneTree(false)
                  : nullptr;
        const AstNodeModule* const exprModp
            = exprClonep ? classRefDeparam(exprClonep, exprClassRefp->classp())
                         : exprClassRefp->classp();
        const bool match = resolvedModp && VN_CAST(resolvedModp, Class) == exprModp;
        if (exprClonep) VL_DO_DANGLING(exprClonep->deleteTree(), exprClonep);
        VL_DO_DANGLING(origClonep->deleteTree(), origClonep);
        m_defaultCloneInProgress.erase(origClassRefp->classp());
        return match;
    }

    // Whether untyped parameter 'varp', declared without a type or range, gives its signing, so
    // is of that signing and of the width of its value (IEEE 1800-2023 6.20.2).
    static bool signingOnlyParam(const AstVar* varp) {
        return !VN_AS(varp->childDTypep(), BasicDType)->isNosign();
    }
    // Whether the constant pin value 'exprp' is the default 'origp' of its parameter 'modvarp',
    // so need not specialize. A real is compared by its bits, as it names a specialization so.
    static bool isDefaultParamValue(const AstVar* modvarp, AstConst* exprp, AstConst* origp) {
        if (origp->num().isDouble()) {
            // An untyped parameter is of the type of its value, so not real for another value
            if (modvarp->untypedParam() && !exprp->num().isDouble()) return false;
            V3Number pinNum{exprp, V3Number::Double{}, 0.0};
            if (exprp->num().isDouble()) {
                pinNum.opAssign(exprp->num());
            } else {
                pinNum.opIToRD(exprp->num(), exprp->isSigned());
            }
            V3Number pinBits{exprp, 64};
            pinBits.opRealToBits(pinNum);
            V3Number origBits{origp, 64};
            origBits.opRealToBits(origp->num());
            return pinBits.isCaseEq(origBits);
        }
        if (exprp->sameTree(origp)) return true;
        const bool sameWidth = exprp->num().width() == origp->num().width();
        if (!modvarp->untypedParam()) {
            return (sameWidth && ParameterizedHierBlocks::areSame(exprp, origp))
                   || paramConstsEqualAtMaxWidth(exprp, origp);
        }
        // Of the given signing and the width of an integral value (IEEE 1800-2023 6.20.2).
        const auto integral = [](const AstConst* constp) {
            return !constp->num().isDouble() && !constp->num().isString();
        };
        return signingOnlyParam(modvarp) && integral(exprp) && integral(origp) && sameWidth
               && ParameterizedHierBlocks::areSame(exprp, origp);
    }
    static bool paramConstsEqualAtMaxWidth(AstConst* exprp, AstConst* origp) {
        // Return true if two integer constants are equal after sign-extending
        // both to max(width).  A typed parameter default (e.g. byte) is
        // narrower than a 32-bit pin expression, so sameTree/areSame fail.
        if (exprp->num().width() == origp->num().width()) return false;
        if (exprp->num().isOpaque()) return false;
        if (origp->num().isOpaque()) return false;
        const int maxWidth = std::max(exprp->num().width(), origp->num().width());
        V3Number exprNum{exprp, maxWidth};
        if (exprp->num().isSigned()) {
            exprNum.opExtendS(exprp->num(), exprp->num().width());
        } else {
            exprNum.opAssign(exprp->num());
        }
        V3Number origNum{origp, maxWidth};
        if (origp->num().isSigned()) {
            origNum.opExtendS(origp->num(), origp->num().width());
        } else {
            origNum.opAssign(origp->num());
        }
        return exprNum.isCaseEq(origNum);
    }

    // Rewrite placeholder __VGIfaceParam pins emitted by
    // LinkDotResolveVisitor::addImplicitParametersOfGenericIface for an interface
    // port, generic or named, connected to a generic interface port (#7454). Must
    // run here (not in V3LinkDot's Param/Resolve visitor at LDS_PARAMED) because:
    //   * linkDotParamed runs AFTER V3Param, at which point cellDeparam has
    //     already consumed the pin via moduleFindOrClone (variant naming off
    //     pinp->exprp()'s IfaceRefDType) and genericInterfaceVarSetup (hard
    //     VN_AS cast to IfaceRefDType); and
    //   * the enclosing module's port only becomes a concrete IfaceRefDType
    //     after its own nodeDeparam has specialized it. That specialization
    //     happens in V3Param's top-down walk, so the window between "outer
    //     port resolved" and "inner cellDeparam starts" exists only here.
    void resolveGenericIfaceForwardingPins(AstPin* paramsp) {
        for (AstPin* const pinp : VNList<AstPin>{paramsp}) {
            if (!pinp->exprp()) continue;
            if (!VString::startsWith(pinp->name(), "__VGIfaceParam")) continue;
            const AstNodeVarRef* const fwdRefp = VN_CAST(pinp->exprp(), NodeVarRef);
            if (!fwdRefp) continue;
            const AstIfaceRefDType* const resolvedp
                = VN_CAST(fwdRefp->varp()->childDTypep()->elemDTypep(), IfaceRefDType);
            UASSERT_OBJ(resolvedp, pinp,
                        "Generic interface forwarding pin not specialized before use");
            AstIfaceRefDType* const newIrefp = new AstIfaceRefDType{
                resolvedp->fileline(), resolvedp->modportFileline(), resolvedp->cellName(),
                resolvedp->ifaceName(), resolvedp->modportName()};
            newIrefp->ifacep(resolvedp->ifacep());
            if (resolvedp->paramsp()) {
                newIrefp->addParamsp(resolvedp->paramsp()->cloneTree(true));
            }
            pinp->exprp()->unlinkFrBack()->deleteTree();
            pinp->exprp(newIrefp);
        }
    }

    // Include the pin's value in the specialization name, so cells passing equal
    // values share one module clone.
    void nameByPinValue(AstPin* pinp, AstNodeModule* srcModp, AstVar* modvarp, string& longnamer,
                        bool& any_overridesr) {
        longnamer += "_" + paramSmallName(srcModp, modvarp) + paramValueNumber(pinp->exprp());
        any_overridesr = true;
    }

    // The type that typedef reference 'refp' names, if a basic type of a range reading no value
    // parameter nor function, or another type, also through a chain of typedefs, so the same in
    // every specialization and widthed as a copy without widthing the template's. Found once
    // for each typedef.
    AstNodeDType* closedTypedefType(const AstRefDType* refp) const {
        AstTypedef* const typedefp = refp->typedefp();
        if (!typedefp) return nullptr;
        const auto it = m_closedTypedefTypes.find(typedefp);
        if (it != m_closedTypedefTypes.end()) return it->second;
        AstNodeDType* resultp = nullptr;
        AstNodeDType* const dtypep = typedefp->subDTypep();
        if (const AstRefDType* const subRefp = VN_CAST(dtypep, RefDType)) {
            AstNodeDType* const subp = closedTypedefType(subRefp);
            resultp = subp ? subp : dtypep;
        } else if (VN_IS(dtypep, BasicDType) && !dtypep->exists([](const AstNode* np) {
                       return VN_IS(np, NodeVarRef) || VN_IS(np, NodeFTaskRef);
                   })) {
            resultp = dtypep;
        }
        m_closedTypedefTypes.emplace(typedefp, resultp);
        return resultp;
    }

    // Whether value parameter 'varp' is declared with a data type, so is assigned its overrides
    // (IEEE 1800-2023 10.8); one with only a range or signing is not (6.20.2)
    // An enum's is not, as a value of another type is not assigned it
    static bool isExplicitlyTyped(const AstVar* varp) {
        if (varp->noTypeSpec() || !varp->subDTypep()) return false;
        // Not of a type parameter's default, as one may be overridden (see typedEnum)
        if (VN_IS(refTarget(varp->subDTypep()), EnumDType)) return false;
        const AstBasicDType* const basicp = VN_CAST(varp->subDTypep(), BasicDType);
        return !basicp || !basicp->implicit();
    }
    // Whether expression 'nodep' extended has the value of its operands extended first: an
    // operand, a value of a self-determined width, or a bitwise and, or, exclusive or, or a
    // conditional, of such (IEEE 1800-2023 11.6.1, 11.8.2)
    static bool extensionInvariant(const AstNode* nodep) {
        if (VN_IS(nodep, And) || VN_IS(nodep, Or) || VN_IS(nodep, Xor)) {
            const AstNodeBiop* const biopp = VN_AS(nodep, NodeBiop);
            return extensionInvariant(biopp->lhsp()) && extensionInvariant(biopp->rhsp());
        }
        if (const AstCond* const condp = VN_CAST(nodep, Cond)) {
            return extensionInvariant(condp->thenp()) && extensionInvariant(condp->elsep());
        }
        return VN_IS(nodep, Const) || VN_IS(nodep, VarRef) || VN_IS(nodep, ParseRef)
               || VN_IS(nodep, Dot) || VN_IS(nodep, Concat) || VN_IS(nodep, Replicate)
               || VN_IS(nodep, NodePreSel) || VN_IS(nodep, Eq) || VN_IS(nodep, Neq)
               || VN_IS(nodep, Lt) || VN_IS(nodep, Lte) || VN_IS(nodep, Gt) || VN_IS(nodep, Gte)
               || VN_IS(nodep, EqCase) || VN_IS(nodep, NeqCase) || VN_IS(nodep, EqWild)
               || VN_IS(nodep, NeqWild) || VN_IS(nodep, LogAnd) || VN_IS(nodep, LogOr)
               || VN_IS(nodep, LogNot) || VN_IS(nodep, RedAnd) || VN_IS(nodep, RedOr)
               || VN_IS(nodep, RedXor);
    }
    // The parameter values of instance or reference 'nodep'
    static AstPin* nodeParamsp(AstNode* nodep) {
        if (AstCell* const cellp = VN_CAST(nodep, Cell)) return cellp->paramsp();
        if (AstIfaceRefDType* const refp = VN_CAST(nodep, IfaceRefDType)) return refp->paramsp();
        if (AstClassRefDType* const refp = VN_CAST(nodep, ClassRefDType)) return refp->paramsp();
        return VN_AS(nodep, ClassOrPackageRef)->paramsp();
    }
    // Copy into m_typedPinValues the values of parameters of an explicit type in 'paramsp',
    // before they are folded, at their own width, and return all value pins, whose entries
    // there and in m_pinNormedValues the instance's deparameterization takes or removes. Not a
    // value whose extension extends its operands alike, nor a defparam's value, which 10.8
    // does not list
    std::vector<const AstPin*> typedPinValues(AstPin* paramsp) {
        std::vector<const AstPin*> pinps;
        for (AstPin* const pinp : VNList<AstPin>{paramsp}) {
            const AstVar* const modvarp = pinp->modVarp();
            AstNode* const exprp = pinp->exprp();
            if (modvarp) pinps.push_back(pinp);
            // Nor a pattern with a default, whose correspondences 10.8 does not list
            if (!modvarp || !modvarp->isGParam() || !isExplicitlyTyped(modvarp) || !exprp
                || !pinp->paramPath().empty() || extensionInvariant(exprp)
                || VN_IS(exprp, NodeCons)
                || (VN_IS(exprp, Pattern) && exprp->exists([](const AstPatternItem* itemp) {
                       return itemp->isDefault();
                   }))) {
                continue;
            }
            m_typedPinValues.emplace(pinp, exprp->cloneTree(false));
        }
        return pinps;
    }
    // The type 'dtypep' references, but not through a type parameter
    static const AstNodeDType* refTarget(const AstNodeDType* dtypep) {
        while (const AstRefDType* const refp = VN_CAST(dtypep, RefDType)) {
            dtypep = refp->subDTypep();
        }
        return dtypep;
    }
    // The width of value parameter 'varp's integral type if a basic type with no range or a
    // small constant one, else 0
    static constexpr uint32_t maxDeclaredSpan = 1U << 30;  // Range span beyond which to evaluate
    static int declaredWidth(const AstVar* varp) {
        // Not of a type parameter's default, as one may be overridden
        const AstBasicDType* const basicp = VN_CAST(refTarget(varp->subDTypep()), BasicDType);
        if (!basicp || basicp->keyword().isDouble() || basicp->keyword().isString()) return 0;
        const AstRange* const rangep = basicp->rangep();
        if (!rangep) return basicp->keyword().width();
        const AstConst* const leftp = VN_CAST(rangep->leftp(), Const);
        const AstConst* const rightp = VN_CAST(rangep->rightp(), Const);
        if (!leftp || !rightp || leftp->num().isFourState() || rightp->num().isFourState()
            || leftp->num().isNegative() || rightp->num().isNegative()
            || !leftp->num().fitsInUInt() || !rightp->num().fitsInUInt()) {
            return 0;
        }
        const uint32_t left = leftp->num().toUInt();
        const uint32_t right = rightp->num().toUInt();
        const uint32_t span = left > right ? left - right : right - left;
        return span < maxDeclaredSpan ? static_cast<int>(span) + 1 : 0;
    }
    // State of evalTypedPins over one instance's parameters
    struct TypedPinsCtx final {
        AstPin* const m_paramsp;  // The instance's parameter values
        AstNodeModule* const m_srcModp;  // The module they parameterize
        std::unordered_map<const AstVar*, AstPin*> m_pinOf;  // Value pin of each parameter
        // Pin of each overridden type parameter
        std::unordered_map<const AstParamTypeDType*, AstPin*> m_typePinOf;
        // Parameters, and type parameters, evaluated or in progress
        std::unordered_set<const AstNode*> m_visited;
        // Parameters whose pin holds its value of its type
        std::unordered_set<const AstVar*> m_settled;
        TypedPinsCtx(AstPin* paramsp, AstNodeModule* srcModp)
            : m_paramsp{paramsp}
            , m_srcModp{srcModp} {}
    };
    // Replace the folded values of parameters of an explicit type, from their copies in
    // m_typedPinValues, by the values as assigned to that type, so their operands are extended
    // to it first (IEEE 1800-2023 10.8). A value at least as wide as its type is already so. A
    // value is evaluated after the parameters its type reads, each then of its own type, so in
    // one order whatever the pins' order. One that cannot be evaluated so keeps its folded
    // value.
    void evalTypedPins(AstPin* paramsp, AstNodeModule* srcModp) {
        TypedPinsCtx ctx{paramsp, srcModp};
        std::vector<const AstVar*> typedVarps;
        for (AstPin* const pinp : VNList<AstPin>{paramsp}) {
            if (!pinp->exprp()) continue;
            if (pinp->modPTypep()) ctx.m_typePinOf.emplace(pinp->modPTypep(), pinp);
            if (!pinp->modVarp()) continue;
            ctx.m_pinOf.emplace(pinp->modVarp(), pinp);
            if (m_typedPinValues.count(pinp)) typedVarps.push_back(pinp->modVarp());
        }
        for (const AstVar* const varp : typedVarps) evalTypedPin(ctx, varp);
    }
    // The folded value of parameter 'varp's pin if an integral constant, else nullptr: a value
    // not folded was reported an error, and a real or string one is converted, not extended
    static AstConst* foldedIntegralp(const AstVar* varp, const AstPin* pinp) {
        AstConst* const constp = VN_CAST(pinp->exprp(), Const);
        if (!constp || constp->num().isOpaque() || isString(varp->subDTypep())) return nullptr;
        return constp;
    }
    // Give each location in 'nodep' a copy with all warnings off; an error, not suppressed,
    // is reported at the same location
    void quietLocations(AstNode* nodep) const {
        if (!m_quietFlp) {
            m_quietFlp = new FileLine{nodep->fileline()};
            for (int i = V3ErrorCode::EC_FIRST_WARN; i < V3ErrorCode::_ENUM_MAX; ++i) {
                m_quietFlp->warnOff(V3ErrorCode{i}, true);
            }
        }
        nodep->foreach([&](AstNode* np) {
            FileLine*& quietFlpr = m_quietFlps[np->fileline()];
            if (!quietFlpr) {
                quietFlpr = new FileLine{np->fileline()};
                quietFlpr->warnStateFrom(*m_quietFlp);
            }
            np->fileline(quietFlpr);
        });
    }
    // Evaluate the value of parameter 'varp' for evalTypedPins, after the parameters its type
    // reads, and if not overridden its default; each parameter once, so in linear time
    void evalTypedPin(TypedPinsCtx& ctx, const AstVar* varp) {
        if (!ctx.m_visited.emplace(varp).second) return;
        const auto pinIt = ctx.m_pinOf.find(varp);
        AstPin* const pinp = pinIt == ctx.m_pinOf.end() ? nullptr : pinIt->second;
        evalTypedReads(ctx, varp->subDTypep());
        if (!pinp) {
            evalTypedReads(ctx, varp->valuep());
            return;
        }
        const auto copyIt = m_typedPinValues.find(pinp);
        if (copyIt == m_typedPinValues.end()) return;
        AstVar* const modvarp = pinp->modVarp();
        AstConst* const foldedp = foldedIntegralp(modvarp, pinp);
        AstPattern* const patternp = VN_CAST(pinp->exprp(), Pattern);
        // A value not folded yet, as a class reference's may not be, is evaluated once it is
        if (!foldedp && !patternp && !VN_IS(pinp->exprp(), Const)) return;
        AstNode* const copyp = copyIt->second;
        m_typedPinValues.erase(copyIt);
        // A value at least as wide as a basic type is already of it
        const int width = declaredWidth(modvarp);
        if ((!foldedp && !patternp) || (foldedp && width && foldedp->width() >= width)
            || typedEnum(ctx, modvarp)) {
            VL_DO_DANGLING(copyp->deleteTree(), copyp);
            return;
        }
        // Evaluated as assigned to the parameter's type, with the instance's values
        AstConst* const valuep = newWidthedParamValue(writtenParamp(modvarp), copyp, ctx.m_paramsp,
                                                      ctx.m_srcModp, &ctx, true);
        VL_DO_DANGLING(copyp->deleteTree(), copyp);
        if (!valuep) return;
        // A value already as wide as its type is so already, and a pattern of the same value
        // keeps its form
        AstConst* const ownp = patternp
                                   ? newWidthedParamValue(writtenParamp(modvarp), patternp,
                                                          ctx.m_paramsp, ctx.m_srcModp, &ctx, true)
                                   : nullptr;
        if (foldedp && foldedp->width() == valuep->num().width() && valuep->dtypep()
            && !valuep->num().isOpaque() && !modvarp->didWidth()) {
            // Of its type already, so names the module, and is read so; a wider value's
            // truncation the naming reports
            m_pinNormedValues.emplace(pinp, valuep);
            ctx.m_settled.emplace(varp);
        } else if (valuep->num().isOpaque() || !valuep->dtypep()
                   || (foldedp && foldedp->width() >= valuep->num().width())
                   || (patternp && (!ownp || ownp->num().isCaseEq(valuep->num())))) {
            VL_DO_DANGLING(valuep->deleteTree(), valuep);
        } else {
            AstNode* const oldp = pinp->exprp();
            valuep->fileline(oldp->fileline());
            oldp->replaceWith(valuep);
            VL_DO_DANGLING(oldp->deleteTree(), oldp);
            m_pinNormedValues.emplace(pinp, valuep->cloneTree(false));
            ctx.m_settled.emplace(varp);
        }
        if (ownp) VL_DO_DANGLING(ownp->deleteTree(), ownp);
    }
    // Whether parameter 'varp' is of an enum type through a type parameter, as overridden in
    // 'ctx', which is assigned only a value of that type, so keeps its value
    static bool typedEnum(const TypedPinsCtx& ctx, const AstVar* varp) {
        const AstParamTypeDType* const ptypep
            = VN_CAST(refTarget(varp->subDTypep()), ParamTypeDType);
        if (!ptypep) return false;
        const auto pinIt = ctx.m_typePinOf.find(ptypep);
        const AstNodeDType* const typep = pinIt == ctx.m_typePinOf.end()
                                              ? ptypep->subDTypep()
                                              : VN_CAST(pinIt->second->exprp(), NodeDType);
        return typep && VN_IS(typep->skipRefToEnump(), EnumDType);
    }
    // Evaluate for evalTypedPins the parameters 'nodep' reads, also through the default of a
    // type parameter not overridden
    void evalTypedReads(TypedPinsCtx& ctx, AstNode* nodep) {
        if (!nodep) return;
        nodep->foreach([&](const AstNode* np) {
            if (const AstVarRef* const refp = VN_CAST(np, VarRef)) {
                if (!refp->varp()->isParam()) return;
                evalTypedPin(ctx, refp->varp());
                settleTypedPin(ctx, refp->varp());
            } else if (const AstRefDType* const refp = VN_CAST(np, RefDType)) {
                AstParamTypeDType* const ptypep = VN_CAST(refp->refDTypep(), ParamTypeDType);
                if (ptypep && !ctx.m_typePinOf.count(ptypep)
                    && ctx.m_visited.emplace(ptypep).second) {
                    evalTypedReads(ctx, ptypep->subDTypep());
                }
            }
        });
    }
    // Have the pin of parameter 'varp', read by another's type, hold its value of its type
    void settleTypedPin(TypedPinsCtx& ctx, const AstVar* varp) {
        const auto pinIt = ctx.m_pinOf.find(varp);
        if (pinIt == ctx.m_pinOf.end()) return;
        AstPin* const pinp = pinIt->second;
        // Once, also over evaluations of the instance's parameters
        if (!ctx.m_settled.emplace(varp).second || m_pinNormedValues.count(pinp)) return;
        // A real value too, converted to an integral type (IEEE 1800-2023 6.12.2)
        AstConst* const foldedp = VN_CAST(pinp->exprp(), Const);
        if (!foldedp || foldedp->num().isString() || isString(varp->subDTypep())) return;
        const AstBasicDType* const basicp = VN_CAST(refTarget(varp->subDTypep()), BasicDType);
        if (foldedp->num().isDouble() && (!basicp || basicp->isDouble())) return;
        AstConst* const normedp = newWidthedParamValue(writtenParamp(pinp->modVarp()), foldedp,
                                                       ctx.m_paramsp, ctx.m_srcModp, &ctx);
        if (!normedp) return;
        foldedp->replaceWith(normedp);
        VL_DO_DANGLING(foldedp->deleteTree(), foldedp);
        // Which also names the module
        m_pinNormedValues.emplace(pinp, normedp->cloneTree(false));
    }
    // Return a parameter's value widthed to the parameter's type, or nullptr if not computable.
    // For evalTypedPins, finding pins in 'ctxp'; 'ownValue' when 'valuep' is a copy of a pin's
    // value before folding, of the instance's scope, evaluated so quietly, as folding it
    // reported its warnings.
    AstConst* newWidthedParamValue(AstVar* modvarp, AstNode* valuep, AstPin* paramsp,
                                   const AstNodeModule* srcModp,
                                   const TypedPinsCtx* ctxp = nullptr,
                                   bool ownValue = false) const {
        // References in the value to other parameters take this cell's pin values or defaults
        AstVar* const cloneVarp = modvarp->cloneTree(false);
        bool cloneVarpUnresolved = false;
        if (AstNode* const oldValuep = cloneVarp->valuep()) {
            oldValuep->unlinkFrBack();
            VL_DO_DANGLING(oldValuep->deleteTree(), oldValuep);
        }
        cloneVarp->valuep(valuep->cloneTree(false));
        if (AstNodeDType* const origDTypep = modvarp->subDTypep()) {
            // Attach clone under cloneVarp so the root has a back pointer.
            if (cloneVarp->childDTypep()) cloneVarp->childDTypep()->unlinkFrBack()->deleteTree();
            cloneVarp->childDTypep(origDTypep->cloneTree(false));
            cloneVarp->dtypep(nullptr);
            // Inline param refs so widthing doesn't touch the template (#7411).
            constexpr int maxSubstIters = 1000;
            for (int it = 0; it < maxSubstIters; ++it) {
                bool any = false;
                cloneVarp->foreach([&](AstVarRef* varrefp) {
                    AstVar* const targetp = varrefp->varp();
                    AstNode* replacep = nullptr;
                    AstPin* targetPinp = nullptr;
                    if (ctxp) {
                        const auto pinIt = ctxp->m_pinOf.find(targetp);
                        if (pinIt != ctxp->m_pinOf.end()) targetPinp = pinIt->second;
                    } else {
                        for (AstPin* pp = paramsp; pp; pp = VN_AS(pp->nextp(), Pin)) {
                            if (pp->modVarp() == targetp) {
                                targetPinp = pp;
                                break;
                            }
                        }
                    }
                    // A pattern or array override names the value too
                    if (targetPinp
                        && (VN_IS(targetPinp->exprp(), Const)
                            || VN_IS(targetPinp->exprp(), Pattern)
                            || VN_IS(targetPinp->exprp(), ConsArray))) {
                        replacep = targetPinp->exprp()->cloneTree(false);
                    }
                    if (!replacep && writtenDefaultp(targetp)) {
                        replacep = writtenDefaultp(targetp)->cloneTree(false);
                        // Of the parameter's type, as a select or $bits of it reads the type,
                        // unless that of another parameter of the same declared type
                        AstNodeExpr* const exprp = VN_CAST(replacep, NodeExpr);
                        AstVar* const writtenp = writtenParamp(targetp);
                        const AstVarRef* const sameRefp = VN_CAST(exprp, VarRef);
                        if (ctxp && exprp && !VN_IS(exprp, Pattern) && isExplicitlyTyped(writtenp)
                            && !(sameRefp && sameRefp->varp()->subDTypep()
                                 && sameRefp->varp()->subDTypep()->sameTree(
                                     writtenp->subDTypep()))) {
                            replacep = new AstCast{exprp->fileline(), exprp, VFlagChildDType{},
                                                   writtenp->subDTypep()->cloneTree(false)};
                        }
                    }
                    // An inlined pattern takes the type of its parameter
                    AstPattern* const patp = VN_CAST(replacep, Pattern);
                    if (patp && !patp->childDTypep() && targetp->childDTypep()) {
                        patp->childDTypep(targetp->childDTypep()->cloneTree(false));
                    }
                    // So does an inlined value of a struct or union folded to a constant, as
                    // a member select of it reads the type
                    AstConst* const constp = VN_CAST(replacep, Const);
                    if (constp && targetp->dtypep()
                        && VN_IS(targetp->dtypep()->skipRefp(), NodeUOrStructDType)) {
                        constp->dtypep(targetp->dtypep());
                    }
                    if (replacep) {
                        varrefp->replaceWith(replacep);
                        VL_DO_DANGLING(varrefp->deleteTree(), varrefp);
                        any = true;
                    }
                });
                // Replace RefDType to a ParamTypeDType with pin override
                // or the paramtype's default so constify below does not
                // reach into the template.  Collect then replace in
                // reverse so descendants aren't freed early.
                std::vector<std::pair<AstRefDType*, AstNodeDType*>> toReplace;
                cloneVarp->foreach([&](AstRefDType* refp) {
                    AstParamTypeDType* const ptdp = VN_CAST(refp->refDTypep(), ParamTypeDType);
                    if (!ptdp) {
                        if (AstNodeDType* const localp = closedTypedefType(refp)) {
                            toReplace.emplace_back(refp, localp);
                        }
                        return;
                    }
                    AstPin* overridePinp = nullptr;
                    for (AstPin* pp = paramsp; pp; pp = VN_AS(pp->nextp(), Pin)) {
                        if (pp->modPTypep() == ptdp) {
                            overridePinp = pp;
                            break;
                        }
                    }
                    AstNodeDType* const substp = overridePinp
                                                     ? VN_CAST(overridePinp->exprp(), NodeDType)
                                                     : writtenParamp(ptdp)->subDTypep();
                    if (substp) toReplace.emplace_back(refp, substp);
                });
                for (auto it = toReplace.rbegin(); it != toReplace.rend(); ++it) {
                    AstRefDType* const refp = it->first;
                    refp->replaceWith(it->second->cloneTree(false));
                    VL_DO_DANGLING(refp->deleteTree(), refp);
                    any = true;
                }
                if (!any) break;
            }
            // Skip the widthing constify if anything left can't be evaluated here: a
            // reference, as to a variable or around a cycle, an unresolved type
            // parameter, or a type or enum item of the template
            cloneVarp->foreach([&](AstNode* np) {
                if (VN_IS(np, VarRef)) {
                    cloneVarpUnresolved = true;
                    return;
                }
                if (AstEnumItemRef* const itemRefp = VN_CAST(np, EnumItemRef)) {
                    if (V3LinkDotIfaceCapture::findOwnerModule(itemRefp->itemp()) == srcModp) {
                        cloneVarpUnresolved = true;
                    }
                    return;
                }
                AstRefDType* const refp = VN_CAST(np, RefDType);
                if (!refp) return;
                if (VN_IS(refp->refDTypep(), ParamTypeDType)) {
                    UINFO(5, "  newWidthedParamValue: unresolved "
                             "(unresolved RefDType->ParamTypeDType) pin="
                                 << modvarp->prettyNameQ());
                    cloneVarpUnresolved = true;
                }
                // A type declared in the template must not be widthed there
                if (V3LinkDotIfaceCapture::findOwnerModule(refp->typedefp()) == srcModp
                    || V3LinkDotIfaceCapture::findOwnerModule(refp->refDTypep()) == srcModp) {
                    cloneVarpUnresolved = true;
                }
            });
        }
        AstConst* resultp = nullptr;
        if (!cloneVarpUnresolved) {
            if (ownValue) quietLocations(cloneVarp);
            V3Const::constifyParamsEdit(cloneVarp);
            cleanTwoStateParamValue(cloneVarp);
            if (AstConst* const widthedp = VN_CAST(cloneVarp->valuep(), Const)) {
                // Stamp the port's type so equal values hash the same.
                if (AstNodeDType* const dtypep = cloneVarp->dtypep()) {
                    widthedp->dtypep(dtypep);
                    // Also its signedness, and drop the unsized fill of a
                    // '0/'1 literal, so that only the value names it
                    V3Number num{widthedp, widthedp->width(), widthedp->num()};
                    num.isSigned(dtypep->isSigned());
                    widthedp->num() = num;
                }
                widthedp->unlinkFrBack();
                resultp = widthedp;
            }
        }
        VL_DO_DANGLING(cloneVarp->deleteTree(), cloneVarp);
        return resultp;
    }
    // Parameter 'paramp' of template 'srcModp' with its defaults: that of the default clone,
    // whose values and types are folded once it is elaborated, else 'paramp'
    template <typename T>
    T* defaultCloneParamp(const AstNodeModule* srcModp, T* paramp) const {
        const auto it = m_modNameMap.find(modKey(srcModp, srcModp->name()));
        if (it == m_modNameMap.end()) return paramp;
        const auto paramIt = it->second.m_cloneMap.find(paramp);
        if (paramIt == it->second.m_cloneMap.end()) return paramp;
        return static_cast<T*>(paramIt->second);
    }
    // The default value of parameter 'varp' of template 'srcModp': the constant the default
    // clone folded it to (see defaultCloneParamp), else as the template has it, as a value not
    // folded yet refers to the clone's other parameters
    AstNode* foldedValuep(const AstNodeModule* srcModp, AstVar* varp) const {
        AstNode* const valuep = defaultCloneParamp(srcModp, varp)->valuep();
        return VN_IS(valuep, Const) ? valuep : varp->valuep();
    }
    // Parameter 'paramp' as written (see m_writtenParams)
    template <typename T>
    T* writtenParamp(T* paramp) const {
        const auto it = m_writtenParams.find(paramp);
        return it == m_writtenParams.end() ? paramp : static_cast<T*>(it->second);
    }
    AstNode* writtenDefaultp(AstVar* varp) const { return writtenParamp(varp)->valuep(); }
    // Keep the parameters of 'modp' as written (see m_writtenParams)
    void keepWrittenParams(const AstNodeModule* modp) {
        for (AstNode* const stmtp : modp->stmtspList()) {
            const AstVar* const varp = VN_CAST(stmtp, Var);
            if (!VN_IS(stmtp, ParamTypeDType) && !VN_IS(stmtp, Typedef)
                && !(varp && varp->isParam())) {
                continue;
            }
            AstNode* const writtenp = stmtp->cloneTree(false);
            m_deleter.pushDeletep(writtenp);
            m_writtenParams.emplace(stmtp, writtenp);
        }
    }
    // Whether 'nodep', a parameter as written or a type it reads, reads a parameter whose value
    // here differs from its default, see foldedValuep: a parameter the pins 'paramsp' of a
    // reference to template 'srcModp' give another value, or another type ('overridingTypePins'),
    // or one whose default reads such a parameter. 'changedr' holds this for each kept parameter
    // seen, so each is visited once.
    bool readsChangedParam(const AstNode* nodep, const AstNodeModule* srcModp, AstPin* paramsp,
                           const std::unordered_set<const AstPin*>& overridingTypePins,
                           std::unordered_map<const AstNode*, bool>& changedr) const {
        return nodep->exists([&](const AstNode* np) {
            const AstNode* paramp = nullptr;
            if (const AstVarRef* const refp = VN_CAST(np, VarRef)) paramp = refp->varp();
            if (const AstRefDType* const refp = VN_CAST(np, RefDType)) {
                paramp = refp->typedefp() ? static_cast<const AstNode*>(refp->typedefp())
                                          : refp->refDTypep();
            }
            if (!paramp) return false;
            for (AstPin* const pinp : VNList<AstPin>{paramsp}) {
                if (!pinp->exprp()) continue;
                if (pinp->modPTypep() == paramp) return overridingTypePins.count(pinp) != 0;
                if (pinp->modVarp() != paramp) continue;
                AstConst* const valuep = VN_CAST(pinp->exprp(), Const);
                AstConst* const foldedp = VN_CAST(foldedValuep(srcModp, pinp->modVarp()), Const);
                return !valuep || !foldedp
                       || !isDefaultParamValue(pinp->modVarp(), valuep, foldedp);
            }
            const auto it = m_writtenParams.find(paramp);
            if (it == m_writtenParams.end()) return false;
            const auto changedIt = changedr.find(paramp);
            if (changedIt != changedr.end()) return changedIt->second;
            changedr.emplace(paramp, false);  // Ends a circular default, an error reported later
            const bool changed
                = readsChangedParam(it->second, srcModp, paramsp, overridingTypePins, changedr);
            changedr[paramp] = changed;
            return changed;
        });
    }
    // The default of parameter 'modvarp' of template 'srcModp' for the pins 'paramsp': its value,
    // which its default clone may have folded (see foldedValuep), unless a parameter that reads
    // differs here, then the default as written
    AstNode* defaultFor(const AstNodeModule* srcModp, AstVar* modvarp, AstPin* paramsp,
                        const std::unordered_set<const AstPin*>& overridingTypePins) const {
        const auto it = m_writtenParams.find(modvarp);
        std::unordered_map<const AstNode*, bool> changed;
        if (it == m_writtenParams.end()
            || !readsChangedParam(it->second, srcModp, paramsp, overridingTypePins,
                                  m_refParamsp ? m_refParamsp->m_changed : changed)) {
            return foldedValuep(srcModp, modvarp);
        }
        return VN_AS(it->second, Var)->valuep();
    }
    // Return whether a default can be evaluated for a cell before its template is elaborated
    static bool defaultEvaluable(const AstVar* modvarp, AstNode* defaultp) {
        // An untyped parameter would take the type of the pin's value. The default must name
        // only parameters of packages, which a pin can't override, folded here in their own
        // context, and no function, which may have side effects, nor a reference not resolved.
        if (modvarp->untypedParam()) return false;
        return !defaultp->exists([&](AstNode* np) {
            if (AstVarRef* const refp = VN_CAST(np, VarRef)) {
                AstVar* const varp = refp->varp();
                if (!varp->isParam() || !VN_IS(refp->classOrPackagep(), Package)) return true;
                V3Const::constifyParamsEdit(varp);
                return !VN_IS(varp->valuep(), Const);
            }
            return VN_IS(np, NodeFTaskRef) || VN_IS(np, Dot);
        });
    }

    // Return whether a default reads, besides package parameters, only other parameters of
    // its module, e.g. 'B = N + 1', which newWidthedParamValue takes from the cell's pins
    bool defaultReadsOwnParams(AstVar* modvarp, const AstNodeModule* srcModp) {
        const auto pair = m_ownParams.emplace(srcModp, std::unordered_set<const AstVar*>{});
        std::unordered_set<const AstVar*>& ownParams = pair.first->second;
        if (pair.second) {
            for (AstNode* stmtp = srcModp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                if (const AstVar* const varp = VN_CAST(stmtp, Var)) {
                    if (varp->isGParam()) ownParams.emplace(varp);
                }
            }
        }
        // As folded with the defaults, see foldedValuep
        return !foldedValuep(srcModp, modvarp)->exists([&](AstNode* np) {
            if (AstVarRef* const refp = VN_CAST(np, VarRef)) {
                AstVar* const varp = refp->varp();
                if (ownParams.count(varp)) return false;
                if (!varp->isParam() || !VN_IS(refp->classOrPackagep(), Package)) return true;
                V3Const::constifyParamsEdit(varp);
                return !VN_IS(varp->valuep(), Const);
            }
            return VN_IS(np, NodeFTaskRef) || VN_IS(np, Dot);
        });
    }

    // Return pins with the value of each parameter of 'srcModp' reading others and declared with
    // a type, for a cell with pins 'paramsp': each takes the value of its pin or default in that
    // type, so is read so, in the order declared, each reading the values of those before it.
    // Parameters whose value is not computable are added to uncomputabler.
    AstPin* newOwnParamValues(AstPin* paramsp, const AstNodeModule* srcModp,
                              std::unordered_set<const AstVar*>& uncomputabler) {
        const std::unordered_set<const AstVar*>& ownParams = m_ownParams[srcModp];
        AstPin* pinsp = nullptr;
        std::unordered_map<const AstVar*, AstPin*> pinOf;
        const auto addPin = [&](AstPin* pinp) {
            if (pinsp) {
                pinsp->addNext(pinp);
            } else {
                pinsp = pinp;
            }
            if (pinp->modVarp()) pinOf.emplace(pinp->modVarp(), pinp);
        };
        for (AstPin* pp = paramsp; pp; pp = VN_AS(pp->nextp(), Pin)) addPin(pp->cloneTree(false));
        for (AstNode* stmtp = srcModp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            AstVar* const varp = VN_CAST(stmtp, Var);
            // A string is not read as a number, so is left to its default or pin (see below)
            if (!varp || !ownParams.count(varp) || varp->untypedParam()
                || isString(varp->subDTypep())) {
                continue;
            }
            const auto it = pinOf.find(varp);
            AstPin* const pinp = it == pinOf.end() ? nullptr : it->second;
            AstNode* const valuep = pinp ? pinp->exprp() : writtenDefaultp(varp);
            if (!valuep) continue;
            AstConst* const typedp
                = newWidthedParamValue(writtenParamp(varp), valuep, pinsp, srcModp);
            if (!typedp) {
                uncomputabler.emplace(varp);
                continue;
            }
            if (pinp) {
                AstNode* const oldp = pinp->exprp()->unlinkFrBack();
                VL_DO_DANGLING(oldp->deleteTree(), oldp);
                pinp->exprp(typedp);
            } else {
                AstPin* const newp = new AstPin{varp->fileline(), 0, varp->name(), typedp};
                newp->modVarp(varp);
                addPin(newp);
            }
        }
        return pinsp;
    }

    // Return the value of the default of 'modvarp', reading other parameters of its module, for
    // a cell with pins 'paramsp', or nullptr if not computable, from the values of the others
    // (see newOwnParamValues), found once for all the pins of the reference being named
    AstConst* newDependentDefaultValue(AstVar* modvarp, AstPin* paramsp,
                                       const AstNodeModule* srcModp) {
        RefParams localParams;
        RefParams& refParams = m_refParamsp ? *m_refParamsp : localParams;
        if (!refParams.m_valuesMade) {
            refParams.m_valuesp = newOwnParamValues(paramsp, srcModp, refParams.m_uncomputable);
            refParams.m_valuesMade = true;
        }
        // Not computable if another value is not
        if (refParams.m_uncomputable.size() > refParams.m_uncomputable.count(modvarp)) {
            return nullptr;
        }
        return newWidthedParamValue(writtenParamp(modvarp), writtenDefaultp(modvarp),
                                    refParams.m_valuesp, srcModp);
    }

    // The default 'defaultValuep' of 'modvarp' as a constant, also a cast without other
    // parameters, or a string written as a logic constant. Folded on a copy, as clones are made
    // from the template's declaration as written.
    AstConst* foldedDefault(AstVar* modvarp, AstNode* defaultValuep) {
        if (!defaultValuep) return nullptr;
        AstConst* const constp = VN_CAST(defaultValuep, Const);
        const bool toString
            = isString(modvarp->subDTypep()) && constp && !constp->num().isString();
        if (constp && !toString) return constp;
        if (!constp) {
            if (!VN_IS(defaultValuep, Cast) && !VN_IS(defaultValuep, CastSize)) return nullptr;
            if (defaultValuep->exists(
                    [](AstNode* np) { return VN_IS(np, VarRef) || VN_IS(np, RefDType); }))
                return nullptr;
        }
        // Fold only the copied expression; its declaration may depend on other parameters.
        AstVar* const holderp = modvarp->cloneTree(false);
        m_deleter.pushDeletep(holderp);
        if (holderp->valuep()) holderp->valuep()->unlinkFrBack()->deleteTree();
        holderp->valuep(defaultValuep->cloneTree(false));
        if (!constp) V3Const::constifyParamsEdit(holderp->valuep());
        if (isString(modvarp->subDTypep())) convertToStringp(holderp->valuep());
        return VN_CAST(holderp->valuep(), Const);
    }

    // Name the specialization by a value pin, or prepare a type pin, noting in
    // overridingTypePinsr whether it differs from the default
    // Return false if a type parameter value failed, already reported
    bool cellPinCleanup(AstNode* nodep, AstPin* pinp, AstPin* paramsp, AstNodeModule* srcModp,
                        string& longnamer, bool& any_overridesr,
                        std::unordered_set<const AstPin*>& overridingTypePinsr) {
        if (!pinp->exprp()) return true;  // No-connect
        if (AstVar* const modvarp = pinp->modVarp()) {
            resolveDeferredDotsReachableFrom(modvarp->subDTypep(), m_modp);
            if (!modvarp->isGParam()) {
                pinp->v3fatalSrc("Attempted parameter setting of non-parameter: Param "
                                 << pinp->prettyNameQ() << " of " << nodep->prettyNameQ());
            } else if (VN_IS(pinp->exprp(), Pattern)
                       || (VN_IS(pinp->exprp(), ConsArray)
                           && arraySubDTypep(modvarp->subDTypep()))) {
                nameByPinValue(pinp, srcModp, modvarp, longnamer, any_overridesr);
            } else {
                UINFO(9, "cellPinCleanup: before constify " << pinp << " " << modvarp);
                V3Const::constifyParamsEdit(pinp->exprp());
                // '$' (IEEE 1800-2023 6.20.2.1) is not an AstConst, so is named like an aggregate
                if (VN_IS(pinp->exprp(), NodeCons) || VN_IS(pinp->exprp(), Unbounded)) {
                    nameByPinValue(pinp, srcModp, modvarp, longnamer, any_overridesr);
                    return true;
                }
                UINFO(9, "cellPinCleanup: after constify " << pinp);
                // String constants are parsed as logic arrays and converted to strings in V3Const.
                // At this moment, some constants may have been already converted.
                // To correctly compare constants, both should be of the same type,
                // so they need to be converted.
                if (isString(modvarp->subDTypep())) convertToStringp(pinp->exprp());
                AstConst* const exprp = VN_CAST(pinp->exprp(), Const);
                AstNode* const defaultValuep
                    = defaultFor(srcModp, modvarp, paramsp, overridingTypePinsr);
                AstConst* const origp = foldedDefault(modvarp, defaultValuep);
                // Width the pin to the port's type so equal values hash the same (#5479).
                AstConst* normedNamep = nullptr;
                AstConst* defaultp = nullptr;
                const auto normedIt = m_pinNormedValues.find(pinp);
                if (normedIt != m_pinNormedValues.end()) {
                    normedNamep = normedIt->second;
                    m_pinNormedValues.erase(normedIt);
                } else if (exprp && !exprp->num().isDouble() && !exprp->num().isString()) {
                    normedNamep
                        = newWidthedParamValue(writtenParamp(modvarp), exprp, paramsp, srcModp);
                }
                if (normedNamep) {
                    // The default is widthed the same way, also one not yet folded, e.g. naming
                    // a package parameter, so a pin of the same value keeps the default
                    // specialization however either is written
                    if (defaultValuep && defaultEvaluable(modvarp, defaultValuep)) {
                        defaultp = newWidthedParamValue(writtenParamp(modvarp), defaultValuep,
                                                        paramsp, srcModp);
                    }
                }
                // A default reading other parameters of the module takes this cell's values of
                // them, so a pin of the value it computes, e.g. a specialization naming itself
                // by its own parameters, keeps the specialization the default would give
                bool dependentDefault = false;
                if (normedNamep && !defaultp && defaultValuep && !VN_IS(defaultValuep, Const)
                    && defaultReadsOwnParams(modvarp, srcModp)) {
                    if (AstConst* const valuep
                        = newDependentDefaultValue(modvarp, paramsp, srcModp)) {
                        // An untyped parameter is of the type of its value, so the pin must
                        // also be of the default's type (IEEE 1800-2023 6.20.2)
                        dependentDefault = valuep->width() == normedNamep->width()
                                           && valuep->isSigned() == normedNamep->isSigned()
                                           && valuep->num().isCaseEq(normedNamep->num());
                        VL_DO_DANGLING(valuep->deleteTree(), valuep);
                    }
                }
                AstConst* const namingExprp = normedNamep ? normedNamep : exprp;
                if (!exprp) {
                    // With DepGraph architecture, all expressions should be constants
                    // by the time V3Param runs. If not, it's an error.
                    UINFO(9, "cellPinCleanup: NOT CONST after constify " << pinp);
                    UINFOTREE(1, pinp, "", "errnode");
                    pinp->v3error("Can't convert defparam value to constant: Param "
                                  << pinp->prettyNameQ() << " of " << nodep->prettyNameQ());
                    AstNode* const pinExprp = pinp->exprp();
                    // A zero of the parameter's width, or, as templates are not widthed, an
                    // unsized zero, which fits any width
                    AstConst* const zerop
                        = modvarp->dtypep()
                              ? new AstConst{pinp->fileline(), AstConst::WidthedValue{},
                                             modvarp->width(), 0}
                              : new AstConst{pinp->fileline(), AstConst::Unsized32{}, 0};
                    pinExprp->replaceWith(zerop);
                    VL_DO_DANGLING(pinExprp->deleteTree(), pinExprp);
                } else if (dependentDefault
                           || (defaultp ? normedNamep->num().isCaseEq(defaultp->num())
                                        : origp && isDefaultParamValue(modvarp, exprp, origp))) {
                    // Setting parameter to its default value.  Just ignore it.
                    // This prevents making additional modules, and makes coverage more
                    // obvious as it won't show up under a unique module page name.
                    // An untyped parameter is of the type of its value (IEEE 1800-2023
                    // 6.20.2), so an equal value of another type is not its default.
                    UINFO(9, "cellPinCleanup: same as default " << pinp);
                } else if (namingExprp->num().isDouble() || namingExprp->num().isString()
                           || namingExprp->num().isFourState()
                           || namingExprp->num().width() != 32) {
                    longnamer += ("_" + paramSmallName(srcModp, modvarp)
                                  + paramValueNumber(namingExprp));
                    any_overridesr = true;
                } else {
                    // A parameter declared without a type or signing takes the signing of its
                    // value (IEEE 1800-2023 6.20.2), so an unsigned value is named apart.
                    const bool unsignedName = modvarp->untypedParam() && !signingOnlyParam(modvarp)
                                              && !namingExprp->isSigned();
                    longnamer += ("_" + paramSmallName(srcModp, modvarp)
                                  + namingExprp->num().ascii(false) + (unsignedName ? "u" : ""));
                    any_overridesr = true;
                }
                if (normedNamep) VL_DO_DANGLING(normedNamep->deleteTree(), normedNamep);
                if (defaultp) VL_DO_DANGLING(defaultp->deleteTree(), defaultp);
            }
        } else if (AstParamTypeDType* const modvarp = pinp->modPTypep()) {
            // The pin type is taken here, so its instance paths must resolve by now
            pinp->exprp()->foreach([](AstRefDType* refp) {
                if (const VIfaceCaptureTag* const tagp = V3LinkDotIfaceCapture::captureTag(refp)) {
                    V3LinkDotIfaceCapture::reportIfUnresolved(
                        refp, V3LinkDotIfaceCapture::followCellPathAt(refp, tagp->m_cellPath));
                }
            });
            // Resolve the pin and declared type through arbitrary dtype wrappers
            // and typedef chains before widthing either one.
            resolveDeferredDotsReachableFrom(pinp->exprp(), m_modp);
            resolveDeferredDotsReachableFrom(modvarp->subDTypep(), m_modp);

            AstNodeDType* rawTypep = VN_CAST(pinp->exprp(), NodeDType);
            // Guard against widthing a struct/union still owned by a
            // parameterized template interface (not yet specialized).
            // widthParamsEdit is destructive: it evaluates range expressions,
            // sets didWidth=1, and removes Range nodes, which would corrupt
            // the template's BASICDTYPEs for all subsequent clones.
            // Triggered by deeply nested parameterized interfaces (e.g.
            // outer_if containing inner_if with struct typedefs) when the
            // inner interface hasn't been specialized yet.
            bool skipWidthForTemplateStruct = false;
            // Of a template other than the one being elaborated, and not yet copied for clones
            bool otherTemplateStruct = false;
            {
                // Use non-asserting skip: before widthParamsEdit, type(expr)
                // constructs may contain unlinked REFDTYPEs (e.g. type(x-y))
                AstNodeDType* const resolvedp = rawTypep ? rawTypep->skipRefOrNullp() : nullptr;
                if (resolvedp && (VN_IS(resolvedp, StructDType) || VN_IS(resolvedp, UnionDType))) {
                    AstNodeModule* const ownerModp
                        = V3LinkDotIfaceCapture::findOwnerModule(resolvedp);
                    // Skip if owned by a parameterized interface
                    if (ownerModp && VN_IS(ownerModp, Iface) && ownerModp->hasGParam()) {
                        skipWidthForTemplateStruct = true;
                        otherTemplateStruct = ownerModp != m_modp && !ownerModp->user3p();
                        V3Stats::addStatSum("Param, Template struct width skips", 1);
                        UINFO(9, "SKIP-WIDTH-TEMPLATE: struct="
                                     << resolvedp->prettyTypeNameQ() << " templateOwner="
                                     << ownerModp->prettyNameQ() << " pin=" << pinp->prettyNameQ()
                                     << " of " << nodep->prettyNameQ()
                                     << " srcMod=" << srcModp->prettyNameQ());
                    }
                }
                if (rawTypep && !skipWidthForTemplateStruct) V3Width::widthParamsEdit(rawTypep);
            }
            // A name left unlinked, e.g. one inherited through a circular base, is not a type
            AstNodeDType* exprp
                = rawTypep && rawTypep->skipRefOrNullp() ? rawTypep->skipRefToNonRefp() : nullptr;
            const AstNodeDType* origp = defaultCloneParamp(srcModp, modvarp)->skipRefToNonRefp();
            if (!exprp) {
                pinp->v3error("Parameter type pin value isn't a type: Param "
                              << modvarp->prettyNameQ() << " of " << nodep->prettyNameQ());
                // Continue with the declared type, as specialization expects a type
                AstNode* const oldp = pinp->exprp();
                oldp->replaceWith(modvarp->subDTypep()->cloneTree(false));
                VL_DO_DANGLING(m_deleter.pushDeletep(oldp), oldp);
            } else if (!origp) {
                pinp->v3error("Parameter type variable isn't a type: Param "
                              << modvarp->prettyNameQ());
            } else {
                UINFO(9, "Parameter type assignment expr=" << exprp << " to " << origp);
                if (!skipWidthForTemplateStruct) {
                    V3Const::constifyParamsEdit(pinp->exprp());  // Reconcile typedefs
                    // Constify may have caused pinp->exprp to change
                    rawTypep = VN_AS(pinp->exprp(), NodeDType);
                    exprp = rawTypep->skipRefToNonRefp();
                }
                if (!modvarp->fwdType().isNodeCompatible(exprp)) {
                    pinp->v3error("Parameter type expression type "
                                  << exprp->prettyDTypeNameQ()
                                  << " violates parameter's forwarding type '"
                                  << modvarp->fwdType().ascii() << "'");
                }
                // A default reading other parameters is the type it reads from this cell's
                // values of them, so a pin of that type is the default however written, and
                // all the ways to name a specialization name the same one. Else, a default
                // referencing another type parameter depends on that parameter's value, which
                // a comparison with the default would take as its default (#7711).
                // A default naming no declaration, not widthed in the template, is compared
                // once widthed too.
                const int dependentDefault
                    = !skipWidthForTemplateStruct
                              && (defaultReadsParams(modvarp, srcModp)
                                  || !defaultNamesDecls(modvarp))
                          ? pinIsDependentDefault(exprp, modvarp, paramsp, srcModp)
                          : -1;
                // Else, in the template, a default naming a type declared in the module is that
                // type with the defaults of the other parameters, so it is compared only for a
                // cell giving the others their defaults.
                if (dependentDefault >= 0
                        ? dependentDefault
                        : (!defaultReferencesParamType(modvarp, srcModp)
                           && !(m_defaultsNamingModuleDecls.count(modvarp)
                                && givesOtherParamOtherValue(srcModp, paramsp, pinp))
                           && (exprp->matchingDType(origp)
                               || classTypeMatchesDefaultClone(exprp, origp)))) {
                    // Setting parameter to its default value.  Just ignore it.
                    // This prevents making additional modules, and makes coverage more
                    // obvious as it won't show up under a unique module page name.
                } else {
                    if (!skipWidthForTemplateStruct) {
                        VL_DO_DANGLING(V3Const::constifyParamsEdit(exprp), exprp);
                        rawTypep = VN_CAST(pinp->exprp(), NodeDType);
                        exprp = rawTypep ? rawTypep->skipRefToNonRefp() : nullptr;
                    }
                    UASSERT_OBJ(exprp, pinp, "Type parameter value not a type after constify");
                    if (!deparamTypeClasses(exprp, rawTypep, otherTemplateStruct)) return false;
                    overridingTypePinsr.emplace(pinp);  // Named once every pin is prepared
                }
            }
        }
        // Else not found in the module, so reported by V3LinkDot::linkDotParamed
        return true;
    }

    // Deparameterize the parameterized classes type 'dtypep' is made of, through typedefs,
    // containers and members, before type parameter value 'valuep' is named (#7000), unless
    // 'inTemplate', declared by a template not yet copied for its clones, which must stay
    // unchanged, so are named by their parameters. Return false on an error.
    bool deparamTypeClasses(AstNodeDType* dtypep, const AstNodeDType* valuep, bool inTemplate) {
        dtypep = dtypep->skipRefToNonRefp();
        if (!dtypep) return false;  // A bad type chain was reported
        AstClassRefDType* const classRefp = VN_CAST(dtypep, ClassRefDType);
        const AstNodeUOrStructDType* const structp = VN_CAST(dtypep, NodeUOrStructDType);
        if (classRefp && (!classRefp->paramsp() || inTemplate)) return true;
        UASSERT_OBJ(!classRefp || (classRefp->classp() && classRefp->classp()->hasGParam()),
                    classRefp, "Parameters of a class without parameters");
        const auto it = m_deparamTypesInProgress.find(dtypep);
        if (it != m_deparamTypesInProgress.end() && it->second == m_deparamClassDepth) {
            // A struct containing itself directly, reported as circular by V3Width
            return false;
        }
        if (classRefp && it != m_deparamTypesInProgress.end()) {
            // Reached through its own parameter values, so through a class handle: named as the
            // specialization being made, see paramValueString(), if the one being specialized
            if (classRefp == m_selfClassRefp) return true;
            classRefp->v3warn(E_UNSUPPORTED, "Unsupported: Type parameter value "
                                                 << valuep->prettyNameQ()
                                                 << " referring to itself through more than one"
                                                    " class reference.");
            return false;
        }
        if (classRefp) return classRefDeparam(classRefp, classRefp->classp()) != nullptr;
        bool ok = true;
        if (structp) {
            // A struct reached again through a class handle is walked again, as its classes may
            // refer to the specialization being made
            const int prevDepth = it != m_deparamTypesInProgress.end() ? it->second : -1;
            m_deparamTypesInProgress[structp] = m_deparamClassDepth;
            for (AstMemberDType* const memberp : structp->memberspList()) {
                ok = deparamTypeClasses(memberp->subDTypep(), valuep, inTemplate);
                if (!ok) break;
            }
            if (prevDepth < 0) {
                m_deparamTypesInProgress.erase(structp);
            } else {
                m_deparamTypesInProgress[structp] = prevDepth;
            }
        } else if (AstNodeDType* const subDTypep = dtypep->subDTypep()) {
            ok = deparamTypeClasses(subDTypep, valuep, inTemplate);
            const AstAssocArrayDType* const assocp = VN_CAST(dtypep, AssocArrayDType);
            if (ok && assocp) ok = deparamTypeClasses(assocp->keyDTypep(), valuep, inTemplate);
        }
        return ok;
    }
    // Elaborated generate block of the given name among the items, in an implied block or not
    static AstGenBlock* findGenBlock(AstNode* itemsp, const string& name) {
        for (AstNode* itemp = itemsp; itemp; itemp = itemp->nextp()) {
            if (AstGenBlock* const blockp = VN_CAST(itemp, GenBlock)) {
                if (blockp->implied()) {
                    if (AstGenBlock* const foundp = findGenBlock(blockp->itemsp(), name)) {
                        return foundp;
                    }
                } else if (blockp->name() == name) {
                    return blockp;
                }
            }
        }
        return nullptr;
    }
    // Link a pin through a generate block to the interface in the elaborated block
    // Returns false if not found, which V3LinkDot reports when it relinks the pin
    bool relinkGenBlockPin(AstNode* exprp) { return relinkGenBlockPin(m_modp, exprp); }

public:
    // As relinkGenBlockPin, for a pin of an instance in 'modp'
    static bool relinkGenBlockPin(const AstNodeModule* modp, AstNode* exprp) {
        AstVarXRef* const xrefp = unlinkedGenBlockPinRef(exprp);
        return !xrefp || relinkGenBlockRef(modp->stmtsp(), xrefp);
    }

    // Link a reference through generate blocks among itemsp to the variable in the elaborated
    // blocks
    static bool relinkGenBlockRef(AstNode* itemsp, AstVarXRef* xrefp) {
        string remaining = xrefp->dotted();
        while (!remaining.empty()) {
            const size_t dotPos = remaining.find('.');
            const AstGenBlock* const blockp = findGenBlock(itemsp, remaining.substr(0, dotPos));
            if (!blockp) return false;
            itemsp = blockp->itemsp();
            remaining = dotPos == string::npos ? "" : remaining.substr(dotPos + 1);
        }
        for (AstNode* itemp = itemsp; itemp; itemp = itemp->nextp()) {
            AstVar* const varp = VN_CAST(itemp, Var);
            if (varp && varp->name() == xrefp->name()) xrefp->varp(varp);
        }
        return xrefp->varp();
    }

private:
    void cellInterfaceCleanup(const AstNode* nodep, AstPin* pinsp, AstNodeModule* srcModp,
                              string& longnamer, bool& any_overridesr,
                              IfaceRefRefs& ifaceRefRefs) {
        for (AstPin* const pinp : VNList<AstPin>{pinsp}) {
            const AstVar* const modvarp = pinp->modVarp();
            // Not found in the module is reported by V3LinkDot::linkDotParamed
            if (!modvarp || VN_IS(arraySubDTypeDeepp(modvarp->subDTypep()), IfaceGenericDType)) {
                continue;
            }
            if (modvarp->isIfaceRef()) {
                // arraySubDTypeDeepp returns input unchanged if not an array.
                AstIfaceRefDType* const portIrefp
                    = VN_CAST(arraySubDTypeDeepp(modvarp->subDTypep()), IfaceRefDType);
                const AstNode* const exprp = pinp->exprp();
                // In a copy (see hierPinIfacep), an actual not resolved through it would
                // specialize the copy with the default interface
                if (!m_copyOriginals.empty() && !VN_IS(exprp, NodeVarRef)) m_copyStopped = true;
                if (VN_IS(exprp, CellArrayRef)) {
                    // CellArrayRef not yet linked; V3LinkDot resolves this pin later.
                    UINFO(9, "Skipping interface cleanup for CellArrayRef pin: " << pinp);
                    continue;
                }
                if (!relinkGenBlockPin(pinp->exprp())) continue;
                AstIfaceRefDType* pinIrefp = nullptr;
                // Pin is a VarRef to a var of (possibly arrayed) iface type.
                if (const AstNodeVarRef* const vrp = VN_CAST(exprp, NodeVarRef)) {
                    if (vrp->varp()) {
                        pinIrefp
                            = VN_CAST(arraySubDTypeDeepp(vrp->varp()->subDTypep()), IfaceRefDType);
                    }
                }
                // Pin is a select, of any depth, of a VarRef (e.g. SelBit/ArraySel into an iface
                // array, or a slice of a row of a multi-dimensional one)
                if (!pinIrefp && exprp) {
                    const AstNode* basep = exprp;
                    while (const AstNodePreSel* const selp = VN_CAST(basep, NodePreSel)) {
                        basep = selp->fromp();
                    }
                    if (const AstNodeVarRef* const vrp = VN_CAST(basep, NodeVarRef)) {
                        const AstVar* selectedVarp = vrp->varp();
                        if (const AstVarXRef* const xrefp = VN_CAST(vrp, VarXRef)) {
                            // Resolve through the actual parent interface specialization.
                            AstNodeModule* const ownerp
                                = V3LinkDotIfaceCapture::followCellPath(m_modp, xrefp->dotted());
                            if (const AstIface* const ifacep = VN_CAST(ownerp, Iface)) {
                                if (const AstVar* const varp
                                    = VN_CAST(m_memberMap.findMember(ifacep, vrp->name()), Var)) {
                                    selectedVarp = varp;
                                }
                            }
                        }
                        if (selectedVarp) {
                            pinIrefp = VN_CAST(arraySubDTypeDeepp(selectedVarp->subDTypep()),
                                               IfaceRefDType);
                        }
                    }
                }

                UINFO(9, "     portIfaceRef " << portIrefp);

                if (!portIrefp) {
                    pinp->v3error("Interface port " << modvarp->prettyNameQ()
                                                    << " is not an interface " << modvarp);
                } else if (!pinIrefp) {
                    pinp->v3error("Interface port "
                                  << modvarp->prettyNameQ()
                                  << " is not connected to interface/modport pin expression");
                } else {
                    UINFO(9, "     pinIfaceRef " << pinIrefp);
                    AstIface* pinIfacep = pinIrefp->ifaceViaCellp();
                    const AstNodeVarRef* const refp = VN_CAST(exprp, NodeVarRef);
                    const AstVarXRef* const xrefp = VN_CAST(exprp, VarXRef);
                    // In a copy (see hierPinIfacep), instances local to the module specialized
                    // ahead of its turn may not be specialized either
                    if (refp && (xrefp || !m_copyOriginals.empty())) {
                        AstIface* const ifacep
                            = xrefp ? hierPinIfacep(nodep, xrefp->dotted(), xrefp->name(), nullptr)
                                    : hierPinIfacep(nodep, "", refp->name(), refp->varp());
                        if (ifacep) {
                            pinIfacep = ifacep;
                        } else if (!m_copyOriginals.empty()) {
                            // The copy would be specialized with a default interface, so would
                            // the instances below it, evaluating them with default widths
                            m_copyStopped = true;
                        }
                    }
                    if (portIrefp->ifaceViaCellp() != pinIfacep) {
                        UINFO(9, "     IfaceRefDType needs reconnect  " << pinIfacep);
                        // A pin connected to the interface's default clone does not change
                        // the module's specialization
                        if (!isDefaultClone(pinIfacep, portIrefp->ifaceViaCellp())) {
                            longnamer += ("_" + paramSmallName(srcModp, pinp->modVarp())
                                          + paramValueNumber(pinIfacep));
                            any_overridesr = true;
                        }
                        ifaceRefRefs.emplace_back(portIrefp, pinIfacep);
                        if (portIrefp->ifacep() != pinIrefp->ifacep()
                            // Might be different only due to param cloning, so check names too
                            && portIrefp->ifaceName() != pinIrefp->ifaceName()) {
                            pinp->v3error("Port " << pinp->prettyNameQ() << " expects "
                                                  << AstNode::prettyNameQ(portIrefp->ifaceName())
                                                  << " interface but pin connects "
                                                  << AstNode::prettyNameQ(pinIrefp->ifaceName())
                                                  << " interface");
                        }
                    }
                }
            }
        }
    }

    void storeOriginalParams(AstNodeModule* const classp) {
        for (AstNode* const stmtp : classp->stmtspList()) {
            AstNode* originalParamp = nullptr;
            if (AstVar* const varp = VN_CAST(stmtp, Var)) {
                if (varp->isGParam()) originalParamp = varp->clonep();
            } else if (AstParamTypeDType* const ptp = VN_CAST(stmtp, ParamTypeDType)) {
                if (ptp->isGParam()) originalParamp = ptp->clonep();
            }
            if (originalParamp) m_originalParams[stmtp] = originalParamp;
        }
        foreachScopedParam(classp, [&](AstVar* varp) { m_originalParams[varp] = varp->clonep(); });
    }

    // Set the generic interface port types of a new specialization from its implicit parameters
    void genericInterfaceVarSetup(const AstPin* const paramsp, AstNodeModule* const modp) {
        std::unordered_map<string, const AstPin*> paramspMap;
        for (const AstPin* pinp = paramsp; pinp; pinp = VN_AS(pinp->nextp(), Pin)) {
            if (VString::startsWith(pinp->name(), "__VGIfaceParam")) {
                paramspMap.insert({pinp->name().substr(std::strlen("__VGIfaceParam")), pinp});
            }
        }

        if (paramspMap.empty()) return;

        for (AstNode* nodep = modp->stmtsp(); nodep; nodep = nodep->nextp()) {
            if (AstVar* const varp = VN_CAST(nodep, Var)) {
                AstNodeDType* dtypep = varp->subDTypep()->elemDTypep();
                if (AstIfaceGenericDType* const ifaceGDTypep
                    = VN_CAST(dtypep, IfaceGenericDType)) {
                    const auto iter = paramspMap.find(varp->name());
                    if (iter == paramspMap.end()) continue;
                    AstNode* const backp = ifaceGDTypep->backp();
                    ifaceGDTypep->unlinkFrBack();
                    const AstPin* const paramp = iter->second;
                    paramspMap.erase(iter);
                    const AstIfaceRefDType* const ifacerefp
                        = VN_AS(paramp->exprp(), IfaceRefDType);
                    AstIfaceRefDType* const newIfacerefp = new AstIfaceRefDType{
                        ifaceGDTypep->fileline(), ifaceGDTypep->modportFileline(),
                        ifaceGDTypep->name(), ifacerefp->ifaceName(), ifaceGDTypep->modportName()};
                    newIfacerefp->ifacep(ifacerefp->ifacep());
                    if (auto* const arrDtp = VN_CAST(backp, NodeArrayDType)) {
                        arrDtp->childDTypep(newIfacerefp);
                    } else if (auto* const arrDtp = VN_CAST(backp, BracketArrayDType)) {
                        arrDtp->childDTypep(newIfacerefp);
                    } else {
                        varp->childDTypep(newIfacerefp);
                    }
                    VL_DO_DANGLING(m_deleter.pushDeletep(ifaceGDTypep), ifaceGDTypep);
                    if (paramspMap.empty()) return;
                }
            }
        }

        UASSERT(paramspMap.empty(), "Not every generic interface implicit param is used");
    }

    // The default of value or type parameter 'paramp' as written, or nullptr if none
    AstNode* writtenDefaultOfp(const AstNode* paramp) const {
        const auto it = m_writtenParams.find(paramp);
        const AstNode* const writtenp = it == m_writtenParams.end() ? paramp : it->second;
        if (const AstVar* const varp = VN_CAST(writtenp, Var)) return varp->valuep();
        const AstParamTypeDType* const typep = VN_CAST(writtenp, ParamTypeDType);
        const AstRequireDType* const reqDtp
            = typep ? VN_CAST(typep->getChildDTypep(), RequireDType) : nullptr;
        return reqDtp ? reqDtp->subDTypep() : nullptr;
    }
    // Whether a default reached from parameter 'paramp' of 'modp', following the defaults as
    // written, is circular. 'statesr' is false for a parameter being followed, true for one done.
    bool defaultCircularFrom(const AstNode* paramp, const AstNodeModule* modp,
                             std::unordered_map<const AstNode*, bool>& statesr) const {
        const auto pair = statesr.emplace(paramp, false);
        if (!pair.second) return !pair.first->second;
        // Each parameter of 'modp' the default reads
        std::vector<const AstNode*> readps;
        if (const AstNode* const defaultp = writtenDefaultOfp(paramp)) {
            defaultp->foreach([&](const AstNode* np) {
                const AstNode* readp = nullptr;
                if (const AstRefDType* const refp = VN_CAST(np, RefDType)) {
                    readp = refp->refDTypep();
                } else if (const AstVarRef* const refp = VN_CAST(np, VarRef)) {
                    readp = refp->varp();
                }
                if (readp && readp->aboveLoopp() == modp
                    && (VN_IS(readp, ParamTypeDType) || VN_IS(readp, Var))) {
                    readps.push_back(readp);
                }
            });
        }
        for (const AstNode* const readp : readps) {
            if (defaultCircularFrom(readp, modp, statesr)) return true;
        }
        statesr.find(paramp)->second = true;
        return false;
    }
    // Whether the defaults as written of the parameters of 'modp' are circular somewhere
    bool defaultsCircular(const AstNodeModule* modp) {
        const auto it = m_defaultsCircular.find(modp);
        if (it != m_defaultsCircular.end()) return it->second;
        std::unordered_map<const AstNode*, bool> states;
        bool circular = false;
        for (const AstNode* stmtp = modp->stmtsp(); stmtp && !circular; stmtp = stmtp->nextp()) {
            const AstParamTypeDType* const typep = VN_CAST(stmtp, ParamTypeDType);
            const AstVar* const varp = VN_CAST(stmtp, Var);
            if ((typep && typep->isGParam()) || (varp && varp->isGParam())) {
                circular = defaultCircularFrom(stmtp, modp, states);
            }
        }
        m_defaultsCircular.emplace(modp, circular);
        return circular;
    }
    // The values, as of one reference, of parameters of a class without a pin there
    struct DefaultValues final {
        // Each parameter's value from unpinnedValuep, nullptr if not known here
        std::unordered_map<const AstNode*, AstNode*> m_valueps;
        std::vector<AstNode*> m_ownedps;  // The values made, to delete
        DefaultValues() = default;
        ~DefaultValues() {
            for (AstNode* const nodep : m_ownedps) nodep->deleteTree();
        }
        VL_UNCOPYABLE(DefaultValues);
    };
    // The value of parameter 'paramp' of a class, which has no pin in 'paramPins': its default as
    // written, its references replaced the same way, and folded if a constant, or nullptr if
    // not known here. It is made once per reference, as defaults can read another many times.
    AstNode* unpinnedValuep(AstNode* paramp,
                            const std::unordered_map<const AstNode*, AstPin*>& paramPins,
                            DefaultValues& valuesr) {
        const auto it = valuesr.m_valueps.find(paramp);
        if (it != valuesr.m_valueps.end()) return it->second;
        AstNodeModule* const modp = VN_AS(paramp->aboveLoopp(), NodeModule);
        AstNode* valuep = nullptr;
        if (defaultsCircular(modp)) {
            // Circular defaults are left for the class to report, so take only a constant
            // default, as before
            AstVar* const varp = VN_CAST(paramp, Var);
            if (varp && VN_IS(varp->valuep(), Const)) valuep = varp->valuep();
        } else if (AstNode* const writtenp = writtenDefaultOfp(paramp)) {
            // Under a pin, so that a reference at its root can be replaced
            AstPin* const holderp
                = new AstPin{writtenp->fileline(), 0, "", writtenp->cloneTree(false)};
            if (replaceParamRefs(holderp, paramPins, valuesr)) {
                valuep = holderp->exprp()->unlinkFrBack();
                AstVar* const varp = VN_CAST(paramp, Var);
                if (AstConst* const constp
                    = varp ? newWidthedParamValue(writtenParamp(varp), valuep, nullptr, modp)
                           : nullptr) {
                    VL_DO_DANGLING(valuep->deleteTree(), valuep);
                    valuep = constp;
                }
                valuesr.m_ownedps.push_back(valuep);
            }
            VL_DO_DANGLING(holderp->deleteTree(), holderp);
        }
        valuesr.m_valueps.emplace(paramp, valuep);
        return valuep;
    }
    // Replace each reference under 'nodep' to a parameter of the class, the keys of 'paramPins',
    // by its value: its pin's, or else from unpinnedValuep. Return false if a referenced
    // parameter has no value here.
    bool replaceParamRefs(AstNode* nodep,
                          const std::unordered_map<const AstNode*, AstPin*>& paramPins,
                          DefaultValues& valuesr) {
        // Each reference to a parameter of the class, with its parameter, in tree order
        std::vector<std::pair<AstNode*, AstNode*>> refs;
        bool known = true;
        nodep->foreach([&](AstNode* np) {
            AstNode* paramp = nullptr;
            if (AstRefDType* const refp = VN_CAST(np, RefDType)) {
                paramp = refp->refDTypep();
            } else if (AstVarRef* const refp = VN_CAST(np, VarRef)) {
                paramp = refp->varp();
            }
            if (!paramp) return;
            if (paramPins.count(paramp)) {
                refs.emplace_back(np, paramp);
            } else if (VN_IS(paramp, ParamTypeDType) && !VN_IS(paramp->aboveLoopp(), Package)) {
                // A type parameter of an enclosing module or class only has a value where the
                // default is declared, so such a default is left for the specialization to
                // resolve. A package's type parameter has the same value everywhere.
                known = false;
            }
        });
        // Replace in reverse, so a reference is replaced before one it is under
        for (auto it = refs.rbegin(); known && it != refs.rend(); ++it) {
            AstNode* const paramp = it->second;
            AstPin* const valuePinp = paramPins.at(paramp);
            AstNode* const valuep
                = valuePinp ? valuePinp->exprp() : unpinnedValuep(paramp, paramPins, valuesr);
            // A type given for a value parameter, or the reverse, is reported when the pin is
            // applied, so leave the default to the specialization
            if (!valuep || VN_IS(valuep, NodeDType) != VN_IS(paramp, ParamTypeDType)) {
                known = false;
                break;
            }
            it->first->replaceWith(valuep->cloneTree(false));
            VL_DO_DANGLING(it->first->deleteTree(), it->first);
        }
        return known;
    }
    // Return a new pin with a class type parameter's default type, or nullptr if not known here
    AstPin* newDefaultTypePinp(AstNodeDType* defaultp, int pinNum,
                               const std::unordered_map<const AstNode*, AstPin*>& paramPins) {
        // References to parameters of the class are replaced by their values, as a default can
        // depend on earlier parameters (IEEE 1800-2023 6.20.1). A parameter without a pin has
        // its default as written, so that a reference giving it no value names the
        // specialization one giving its default does.
        AstPin* const pinp
            = new AstPin{defaultp->fileline(), pinNum, "__paramNumber" + cvtToStr(pinNum),
                         defaultp->cloneTree(false)};
        DefaultValues values;
        if (replaceParamRefs(pinp, paramPins, values)) return pinp;
        VL_DO_DANGLING(pinp->deleteTree(), pinp);
        return nullptr;
    }

    // Fold the value of value parameter pin 'pinp', as a class reference's may not be yet
    void foldValuePin(AstPin* pinp) {
        AstVar* const modvarp = pinp->modVarp();
        if (!modvarp || !modvarp->isGParam() || !pinp->exprp()) return;
        resolveDeferredDotsReachableFrom(modvarp->subDTypep(), m_modp);
        // An untyped pattern can't be folded without its parameter's type
        const AstPattern* const patternp = VN_CAST(pinp->exprp(), Pattern);
        if (patternp && !patternp->childDTypep()) return;
        if (!VN_IS(pinp->exprp(), Const) && !VN_IS(pinp->exprp(), NodeCons)) {
            // The pin, so a conditional of patterns is typed as an override's value
            V3Const::constifyParamsEdit(pinp);
        }
    }
    // Evaluate a class reference's value pins as overrides, before its default types take them
    // (IEEE 1800-2023 6.20.1)
    void evalClassRefPins(AstPin* paramsp, AstNodeModule* srcModp) {
        for (AstPin* const pinp : VNList<AstPin>{paramsp}) foldValuePin(pinp);
        evalTypedPins(paramsp, srcModp);
    }
    // Give a class reference a pin for each default type; return true if it gives no value
    bool resolveDefaultParams(AstNode* nodep) {
        AstClassOrPackageRef* classOrPackageRefp = VN_CAST(nodep, ClassOrPackageRef);
        AstClassRefDType* classRefDTypep = VN_CAST(nodep, ClassRefDType);
        AstClass* classp = nullptr;
        AstPin* paramsp = nullptr;

        if (classOrPackageRefp) {
            classp = VN_CAST(classOrPackageRefp->classOrPackageSkipp(), Class);
            if (!classp) return false;  // No parameters in packages
            paramsp = classOrPackageRefp->paramsp();
        } else if (classRefDTypep) {
            classp = classRefDTypep->classp();
            paramsp = classRefDTypep->paramsp();
        } else {
            nodep->v3fatalSrc("resolveDefaultParams called on node which is not a Class ref");
        }

        UASSERT_OBJ(classp, nodep, "Class or interface ref has no classp/ifacep");

        // Each parameter of the class, with the pin giving its value (nullptr if none yet)
        std::unordered_map<const AstNode*, AstPin*> paramPins;
        std::vector<AstNode*> paramps;  // Parameters, in declaration order
        for (AstNode* const stmtp : classp->memberspList()) {
            // Only consider formal class parameters (generic parameters),
            // not localparam declarations inside the class body.
            const AstParamTypeDType* const paramTypep = VN_CAST(stmtp, ParamTypeDType);
            const AstVar* const varp = VN_CAST(stmtp, Var);
            if ((paramTypep && paramTypep->isGParam()) || (varp && varp->isGParam())) {
                paramps.push_back(stmtp);
                paramPins.emplace(stmtp, nullptr);
            }
        }
        bool givesNoValue = true;
        for (AstPin *pinp = paramsp, *nextp; pinp; pinp = nextp) {
            nextp = VN_AS(pinp->nextp(), Pin);
            if (!pinp->exprp()) {  // An empty override keeps the default, given below
                VL_DO_DANGLING(m_deleter.pushDeletep(pinp->unlinkFrBack()), pinp);
                continue;
            }
            givesNoValue = false;
            const AstNode* const paramp
                = pinp->modPTypep() ? static_cast<AstNode*>(pinp->modPTypep()) : pinp->modVarp();
            const auto it = paramPins.find(paramp);
            UASSERT_OBJ(it != paramPins.end(), pinp, "Pin not linked to a class parameter");
            it->second = pinp;
        }

        // Give each type parameter without a pin a pin with its default type. A default can
        // reference a parameter declared later (not IEEE, but we support it here), so repeat
        // until no further parameter can be resolved.
        for (bool resolvedSome = true; resolvedSome;) {
            resolvedSome = false;
            for (size_t paramIdx = 0; paramIdx < paramps.size(); ++paramIdx) {
                AstParamTypeDType* const paramTypep = VN_CAST(paramps[paramIdx], ParamTypeDType);
                if (!paramTypep || paramPins[paramTypep]) continue;
                // Parser places defaults/constraints under childDTypep as AstRequireDType
                const AstRequireDType* const reqDtp
                    = VN_CAST(paramTypep->getChildDTypep(), RequireDType);
                if (!reqDtp || !reqDtp->subDTypep()) continue;
                AstPin* const newPinp = newDefaultTypePinp(
                    reqDtp->subDTypep(), static_cast<int>(paramIdx) + 1, paramPins);
                if (!newPinp) continue;
                newPinp->param(true);
                newPinp->modPTypep(paramTypep);
                paramPins[paramTypep] = newPinp;
                resolvedSome = true;
            }
        }

        // Order the pins as their parameters are declared, so the name of the specialization
        // does not depend on the order of named pins, nor on the pins made above
        for (const AstNode* const paramp : paramps) {
            AstPin* const pinp = paramPins[paramp];
            if (!pinp) continue;
            if (pinp->backp()) pinp->unlinkFrBack();
            if (classOrPackageRefp) {
                classOrPackageRefp->addParamsp(pinp);
            } else {
                classRefDTypep->addParamsp(pinp);
            }
        }
        return givesNoValue;
    }

    // True if modp is the mailbox class of the std package
    bool isStdMailbox(const AstNodeModule* modp) {
        const AstPackage* const stdp = v3Global.rootp()->stdPackagep();
        return stdp && m_memberMap.findMember(stdp, "mailbox") == modp;
    }
    // The waiting queues of the mailbox and semaphore classes of the std package, which only
    // their methods may use, as they keep their waiters informed, are marked internal, before
    // a mailbox class is specialized, so its specializations keep that, and V3Width rejects
    // other uses. %p does not show them. They are declared as chandle (see verilated_std.sv),
    // and made wait queues of the timing scheduler, so no other class has a member of that type
    // (see VlWaitQueue).
    void markStdMailboxInternals() {
        const AstPackage* const stdp = v3Global.rootp()->stdPackagep();
        if (!stdp) return;
        static const std::pair<const char*, const char*> s_queues[]
            = {{"mailbox", "m_getQueue"}, {"mailbox", "m_putQueue"}, {"semaphore", "m_waitQueue"}};
        for (const std::pair<const char*, const char*>& queue : s_queues) {
            const AstClass* const classp
                = VN_CAST(m_memberMap.findMember(stdp, queue.first), Class);
            UASSERT_OBJ(classp, stdp, "std::" << queue.first << " not found");
            AstVar* const varp = VN_CAST(m_memberMap.findMember(classp, queue.second), Var);
            if (!varp) continue;  // Declared only for timing
            AstBasicDType* const chandlep = VN_CAST(varp->childDTypep(), BasicDType);
            UASSERT_OBJ(chandlep && chandlep->isCHandle() && !varp->dtypep(), varp,
                        "Wait queue of std::" << queue.first
                                              << " should be an unresolved chandle");
            VL_DO_DANGLING(m_deleter.pushDeletep(chandlep->unlinkFrBack()), chandlep);
            varp->childDTypep(new AstBasicDType{varp->fileline(), VBasicDTypeKwd::WAIT_QUEUE});
            varp->isInternal(true);
        }
    }

    // Part of a specialization's long name naming a type parameter value
    string typePinName(AstNodeModule* srcModp, AstPin* pinp) {
        AstNodeDType* const typep = VN_AS(pinp->exprp(), NodeDType);
        return "_" + paramSmallName(srcModp, pinp->modPTypep())
               + paramValueNumber(typep->skipRefToNonRefp());
    }
    struct SelfPart final {  // Part of a long name naming the specialization being made
        size_t m_start;  // Offset in the long name
        size_t m_length;  // Length in the long name
        AstPin* m_pinp;  // The type parameter value named
    };
    // Name of the specialization 'newname' of 'srcModp', made for 'longname', with the parts
    // naming it, 'selfParts', naming it by 'newname' instead
    string unfoldedModuleName(AstNodeModule* srcModp, string longname, const string& newname,
                              const std::vector<SelfPart>& selfParts) {
        VL_RESTORER_COPY(m_selfName);
        m_selfName = newname;
        for (auto it = selfParts.rbegin(); it != selfParts.rend(); ++it) {
            longname.replace(it->m_start, it->m_length, typePinName(srcModp, it->m_pinp));
        }
        return moduleCalcName(srcModp, longname);
    }
    AstNodeModule* nodeDeparamCommon(AstNode* nodep, AstNodeModule* srcModp, AstPin* paramsp,
                                     AstPin* pinsp, bool any_overrides,
                                     bool givesNoValue = false) {
        // Returns new or reused module
        VL_RESTORER(m_selfClassRefp);
        m_selfClassRefp = VN_CAST(nodep, ClassRefDType);
        // Make sure constification worked
        // Must be a separate loop, as constant conversion may have changed some pointers.
        string longname = srcModp->name() + "_";
        if (debug() >= 9 && paramsp) paramsp->dumpTreeAndNext(cout, "-  cellparams: ");

        std::vector<SelfPart> selfParts;  // Parts of longname naming m_selfClassRefp
        if (srcModp->hierBlock()) {
            // Named, as found by the hierarchical block's wrapper, by the values evaluated so
            evalTypedPins(paramsp, srcModp);
            longname = parameterizedHierBlockName(srcModp, paramsp);
            any_overrides = longname != srcModp->name();
        } else {
            // What is found of the parameters for one pin holds for all, see RefParams
            RefParams refParams;
            VL_RESTORER(m_refParamsp);
            // cppcheck-suppress danglingLifetime
            m_refParamsp = &refParams;
            // Prepare every pin before naming any, as naming a value can depend on the others:
            // fold each value pin, as a class reference's may not be yet, and resolve each type
            std::unordered_set<const AstPin*> overridingTypePins;
            bool typesOk = true;
            for (AstPin* const pinp : VNList<AstPin>{paramsp}) {
                if (!pinp->exprp()) continue;  // An empty override keeps the default
                if (pinp->modPTypep()) {
                    if (!cellPinCleanup(nodep, pinp, paramsp, srcModp, longname /*ref*/,
                                        any_overrides /*ref*/, overridingTypePins /*ref*/)) {
                        typesOk = false;
                    }
                    continue;
                }
                foldValuePin(pinp);
            }
            evalTypedPins(paramsp, srcModp);
            if (!typesOk) {
                // Already reported. Drop the parameters of a class or interface reference, as no
                // specialization has them.
                if (!VN_IS(nodep, Cell)) {
                    VL_DO_DANGLING(m_deleter.pushDeletep(paramsp->unlinkFrBackWithNext()),
                                   paramsp);
                }
                return nullptr;
            }
            for (AstPin* const pinp : pinsAsDeclared(paramsp, srcModp)) {
                if (pinp->modPTypep()) {
                    if (!overridingTypePins.count(pinp)) continue;
                    const size_t start = longname.size();
                    m_selfNamed = false;
                    longname += typePinName(srcModp, pinp);
                    if (m_selfNamed) selfParts.push_back({start, longname.size() - start, pinp});
                    any_overrides = true;
                    continue;
                }
                cellPinCleanup(nodep, pinp, paramsp, srcModp, longname /*ref*/,
                               any_overrides /*ref*/, overridingTypePins /*ref*/);
            }
        }
        IfaceRefRefs ifaceRefRefs;
        cellInterfaceCleanup(nodep, pinsp, srcModp, longname /*ref*/, any_overrides /*ref*/,
                             ifaceRefRefs /*ref*/);

        if (VN_IS(nodep, Cell)) {
            if (const AstPin* const defparamp = nestedDefparamp(srcModp)) {
                // Defparams may give each instance different values (see nodeDeparam). Always a
                // copy, as elaborating a module drops the defparams of instances not under it.
                if (defparamp->exprp()) {  // Matched to instances by their paths
                    longname += "__Vdefparam" + V3Hash{srcModp->someInstanceName()}.toString();
                } else {
                    longname += "__Vdefparam"
                                + textNumber(defparamValuesKey(srcModp->someInstanceName()));
                }
                any_overrides = true;
            }
        }
        if (VN_IS(nodep, Cell) && !srcModp->hierBlock() && hasInstanceClasses(srcModp)) {
            // A class referring to its module's instance needs a copy for each instance. A copy
            // of the instance for hierPinIfacep does not count, it is only resolving types.
            int& countr = m_instanceCounts[longname];
            if (const int count = m_copyOriginals.empty() ? countr++ : countr) {
                longname += "__Vinst" + std::to_string(count);
                any_overrides = true;
            }
        }
        // A virtual interface may refer to any instance, so its interface keeps one module
        string upwardContext;
        if (VN_IS(nodep, Cell) && srcModp->hasUpwardRef()
            && !m_virtIfaceNames.count(srcModp->origName())) {
            // Upward references may resolve differently from each enclosing generate block
            const string& instName = srcModp->someInstanceName();
            const string genPath = instName.substr(0, instName.rfind('.'));
            upwardContext = V3Hash{m_modp->name() + genPath}.toString();
            // A cell visited again already has the copy for its context
            const auto it = m_upwardContexts.find(srcModp->name());
            if (it == m_upwardContexts.end() || it->second != upwardContext) {
                longname += "__Vup" + upwardContext;
                any_overrides = true;
            }
        }

        UINFO(9,
              "nodeDeparamCommon: " << srcModp->prettyNameQ() << " overrides=" << any_overrides);

        AstNodeModule* newModp = nullptr;
        if (m_hierBlocks.hierSubRun() && m_hierBlocks.isHierBlock(srcModp->origName())) {
            AstNodeModule* const paramedModp
                = m_hierBlocks.findByParams(srcModp->origName(), paramsp, m_modp);
            // The library wrapper already represents the selected parameter values.
            newModp = defaultClone(paramedModp);
            relinkPinsByName(pinsp, newModp);
        } else if (!any_overrides && !elaboratesOnClones(srcModp)) {
            UINFO(9, "nodeDeparamCommon: no overrides, reusing " << srcModp);
            UINFO(8, "Cell parameters all match original values, skipping expansion.");
            newModp = srcModp;
        } else {
            // A default request is keyed by the definition's name; it still gets a clone. A class
            // default clone takes its resolved default type pins explicitly.
            const bool applyPins = any_overrides || VN_IS(srcModp, Class);
            const string newname = !any_overrides         ? srcModp->name()
                                   : srcModp->hierBlock() ? longname
                                                          : moduleCalcName(srcModp, longname);
            const string unfoldedName
                = selfParts.empty() ? ""
                                    : unfoldedModuleName(srcModp, longname, newname, selfParts);
            const ModInfo* const modInfop
                = moduleFindOrClone(srcModp, nodep, applyPins ? paramsp : nullptr, newname,
                                    ifaceRefRefs, !any_overrides);
            if (!modInfop) return nullptr;
            // A specialization whose parameter values refer to it is also the one for those
            // values naming it instead, as they are equal, unfolded once
            if (!unfoldedName.empty()) {
                m_modNameMap.emplace(modKey(srcModp, unfoldedName), ModInfo{modInfop->m_modp});
            }
            // We need to relink the pins to the new module
            relinkPinsByName(pinsp, modInfop->m_modp);
            UINFO(8, "     Done with " << modInfop->m_modp);
            newModp = modInfop->m_modp;
            if (!upwardContext.empty()) {
                m_upwardContexts.emplace(newModp->name(), upwardContext);
            }
        }

        const bool cloned = (newModp != srcModp);
        UINFO(9, "nodeDeparamCommon result: " << newModp->prettyNameQ() << " cloned=" << cloned);

        // ParamVisitor skips the body of a class still marked hasGParam(), relying on it
        // being visited through a reference instead.  A class reached only by a deferred
        // class-scoped reference (e.g. the 'C#(V)::t' default of a type parameter that the
        // instantiation overrides) is never visited, so record specializations here.
        // user2() is set once processWorkQ has elaborated the body, which needs no re-queue.
        AstClass* const newClassp = VN_CAST(newModp, Class);
        if (newClassp && !newClassp->user2()) m_specializedClassps.push_back(newClassp);

        // Link a class template to its default clone for later relinking of references. A
        // reference giving no value is to it, even if a default depending on another type
        // parameter made a pin look overriding above.
        if ((!any_overrides || givesNoValue) && VN_IS(srcModp, Class) && cloned) {
            srcModp->user4p(newModp);
        }

        // A module whose parameters all have values keeps them, so is checked only once, as
        // checking it for each reference would be quadratic
        if (!m_paramsValuedModps.count(newModp)) {
            bool valued = true;
            for (AstNode* const stmtp : newModp->stmtspList()) {
                ++m_statStmtScans;
                if (AstParamTypeDType* dtypep = VN_CAST(stmtp, ParamTypeDType)) {
                    if (VN_IS(dtypep->skipRefOrNullp(), VoidDType) && isStdMailbox(srcModp)) {
                        // A mailbox without a message type is typeless (IEEE 1800-2023 15.4.9)
                        UASSERT_OBJ(!dtypep->dtypep(), dtypep, "Type parameter already resolved");
                        m_deleter.pushDeletep(dtypep->childDTypep()->unlinkFrBack());
                        dtypep->childDTypep(new AstBasicDType{dtypep->fileline(),
                                                              VBasicDTypeKwd::MAILBOX_MESSAGE});
                    }
                    if (VN_IS(dtypep->skipRefOrNullp(), VoidDType)) {
                        valued = false;
                        nodep->v3error(
                            "Class parameter type without default value is never given value"
                            << " (IEEE 1800-2023 6.20.1): " << dtypep->prettyNameQ());
                    }
                }
                if (AstVar* const varp = VN_CAST(stmtp, Var)) {
                    if (VN_IS(newModp, Class) && varp->isParam() && !varp->valuep()) {
                        valued = false;
                        nodep->v3error("Class parameter without default value is never given value"
                                       << " (IEEE 1800-2023 6.20.1): " << varp->prettyNameQ());
                    }
                }
            }
            if (valued) m_paramsValuedModps.insert(newModp);
        }

        // Detach the parameters from the cell; they're not relevant any longer. Keep any not
        // found in the module, reported by V3LinkDot::linkDotParamed. Defer deletion because
        // m_cellps in ParamVisitor may still contain references below a parameter pin.
        for (AstPin *nextp, *pinp = paramsp; pinp; pinp = nextp) {
            nextp = VN_AS(pinp->nextp(), Pin);
            if (pinp->modVarp() || pinp->modPTypep()) {
                VL_DO_DANGLING(m_deleter.pushDeletep(pinp->unlinkFrBack()), pinp);
            }
        }
        return newModp;
    }

    AstNodeModule* cellDeparam(AstCell* nodep, AstNodeModule* srcModp) {
        // Must always clone __Vrcm (recursive modules)
        AstNodeModule* const newModp = nodeDeparamCommon(nodep, srcModp, nodep->paramsp(),
                                                         nodep->pinsp(), nodep->recursive());
        if (!newModp) return nullptr;
        nodep->modp(newModp);  // Might be unchanged if not cloned (newModp == srcModp)
        nodep->modName(newModp->name());
        nodep->recursive(false);
        return newModp;
    }
    AstNodeModule* ifaceRefDeparam(AstIfaceRefDType* const nodep, AstNodeModule* srcModp) {
        // Check for self-reference pattern: typedef iface#(T) this_type inside interface iface
        // When processing inside a specialized interface, the IfaceRefDType should point to
        // the owner interface, not create an intermediate specialization.
        if (m_modp && VN_IS(m_modp, Iface)) {
            AstIface* ownerIfacep = const_cast<AstIface*>(VN_AS(m_modp, Iface));
            const string ownerOrigName
                = ownerIfacep->origName().empty() ? ownerIfacep->name() : ownerIfacep->origName();
            const string srcOrigName
                = srcModp->origName().empty() ? srcModp->name() : srcModp->origName();
            string ownerBaseName = ownerOrigName;
            const size_t ownerPos = ownerBaseName.find("__");
            if (ownerPos != string::npos) ownerBaseName = ownerBaseName.substr(0, ownerPos);
            string srcBaseName = srcOrigName;
            const size_t srcPos = srcBaseName.find("__");
            if (srcPos != string::npos) srcBaseName = srcBaseName.substr(0, srcPos);

            if (ownerBaseName == srcBaseName) {
                bool allOwnParams = true;
                for (AstPin* pinp = nodep->paramsp(); pinp && allOwnParams;
                     pinp = VN_AS(pinp->nextp(), Pin)) {
                    const AstRefDType* const refp = VN_CAST(pinp->exprp(), RefDType);
                    AstParamTypeDType* const ptdp
                        = refp ? VN_CAST(refp->refDTypep(), ParamTypeDType) : nullptr;
                    if (!ptdp || V3LinkDotIfaceCapture::findOwnerModule(ptdp) != m_modp) {
                        allOwnParams = false;
                    }
                }
                if (allOwnParams) {
                    UINFO(5, "ifaceRefDeparam: self-reference pattern detected in "
                                 << ownerIfacep->prettyNameQ() << ", using owner interface");
                    V3Stats::addStatSum("Param, Self-reference iface typedefs", 1);
                    nodep->ifacep(ownerIfacep);
                    if (nodep->paramsp()) nodep->paramsp()->unlinkFrBackWithNext()->deleteTree();
                    return ownerIfacep;
                }
            }
        }

        AstNodeModule* const newModp
            = nodeDeparamCommon(nodep, srcModp, nodep->paramsp(), nullptr, false);
        if (!newModp) return nullptr;
        nodep->ifacep(VN_AS(newModp, Iface));
        return newModp;
    }
    // Link the parameter pins of a reference to classp to its parameters. As a pin keeps its
    // links when cloned, those of a reference cloned together with the class, as in a module or
    // generate block, still link to the original class's parameters.
    void relinkClassPins(AstPin* paramsp, AstNodeModule* classp) {
        for (AstPin* const pinp : VNList<AstPin>{paramsp}) {
            if (AstVar* const varp = pinp->modVarp()) {
                pinp->modVarp(VN_AS(m_memberMap.findMember(classp, varp->name()), Var));
            } else if (AstParamTypeDType* const ptp = pinp->modPTypep()) {
                pinp->modPTypep(
                    VN_AS(m_memberMap.findMember(classp, ptp->name()), ParamTypeDType));
            }
        }
    }
    // Report a class reference reached again through its own parameter values, which so need
    // the specialization it makes
    static void classRefSelfUnsupported(AstNode* nodep) {
        // Name the typedef of the specialization, if any, as the reference is to that
        const AstTypedef* const tdefp = VN_CAST(nodep->backp(), Typedef);
        nodep->v3warn(E_UNSUPPORTED, "Unsupported: Class parameter value referring to the"
                                     " specialization it makes: "
                                         << (tdefp ? tdefp->prettyNameQ() : nodep->prettyNameQ())
                                         << ".");
        V3Error::abortIfErrors();
    }
    AstNodeModule* classRefDeparam(AstClassOrPackageRef* nodep, AstNodeModule* srcModp) {
        relinkClassPins(nodep->paramsp(), srcModp);
        evalClassRefPins(nodep->paramsp(), srcModp);
        resolveDefaultParams(nodep);
        if (!m_deparamClassRefps.emplace(nodep).second) classRefSelfUnsupported(nodep);
        AstNodeModule* const newModp
            = nodeDeparamCommon(nodep, srcModp, nodep->paramsp(), nullptr, false);
        m_deparamClassRefps.erase(nodep);
        if (!newModp) return nullptr;
        nodep->classOrPackagep(newModp);  // Might be unchanged if not cloned (newModp == srcModp)

        // If this ClassOrPackageRef is a child of a RefDType (e.g., typedef class#(T)::member_t),
        // resolve the RefDType's typedef to point to the typedef inside the specialized class
        AstRefDType* const refDTypep = VN_CAST(nodep->backp(), RefDType);
        AstClass* const newClassp = refDTypep ? VN_CAST(newModp, Class) : nullptr;
        if (newClassp && !refDTypep->typedefp() && !refDTypep->subDTypep()) {
            linkClassMemberType(refDTypep, newClassp);
            UINFO(9, "Resolve parameterized class type: " << refDTypep);
        }
        return newModp;
    }
    AstNodeModule* classRefDeparam(AstClassRefDType* nodep, AstNodeModule* srcModp) {
        relinkClassPins(nodep->paramsp(), srcModp);
        evalClassRefPins(nodep->paramsp(), srcModp);
        const bool givesNoValue = resolveDefaultParams(nodep);
        // Being specialized, see deparamTypeClasses()
        if (!m_deparamTypesInProgress.emplace(nodep, m_deparamClassDepth).second) {
            classRefSelfUnsupported(nodep);  // Through a class-scoped name in its own values
        }
        AstNodeModule* newModp;
        {
            VL_RESTORER(m_deparamClassDepth);
            ++m_deparamClassDepth;
            newModp = nodeDeparamCommon(nodep, srcModp, nodep->paramsp(), nullptr, false,
                                        givesNoValue);
        }
        m_deparamTypesInProgress.erase(nodep);
        if (!newModp) return nullptr;
        AstClass* const newClassp = VN_AS(newModp, Class);
        nodep->classp(newClassp);  // Might be unchanged if not cloned (newModp == srcModp)
        nodep->classOrPackagep(newClassp);
        return newClassp;
    }

    // Resolve deferred class-scoped references in post-order. Resolution may
    // deparameterize a class and delete its parameter pins, so no pointer to a
    // child may remain pending when its parent is resolved.
    class DeferredResolverVisitor final : public VNVisitor {
        ParamProcessor& m_processor;  // Processor used to resolve deferred references
        std::set<const AstNode*> m_reachedDecls;
        AstNode* m_scopep;  // Root, or declaration reached from it, being iterated
        AstNodeModule* m_scopeModp = nullptr;  // Module declaring m_scopep, once needed
        bool m_inPin = false;  // Under a parameter override, which may use inherited names
        bool m_inDecl = false;  // Under a declaration reached through a reference
        bool m_inDot = false;  // Under a dotted name, resolved by its own scope

        bool firstReach(const AstNode* const declp) { return m_reachedDecls.insert(declp).second; }

        void iterateDecl(AstNode* declp, AstNode* subp) {
            VL_RESTORER(m_scopep);
            VL_RESTORER(m_scopeModp);
            VL_RESTORER(m_inDecl);
            m_scopep = declp;
            m_scopeModp = nullptr;
            m_inDecl = true;
            iterate(subp);
        }
        void iterateParamType(AstParamTypeDType* const paramTypep) {
            if (firstReach(paramTypep)) iterateDecl(paramTypep, paramTypep);
        }
        void iterateTypedef(AstTypedef* const tdefp) {
            if (firstReach(tdefp)) iterateDecl(tdefp, tdefp->subDTypep());
        }
        // Class whose inherited members an unlinked name here may refer to, if any
        AstClass* inheritingClassp() {
            if (!m_inPin || m_inDot) return nullptr;
            if (!m_scopeModp) m_scopeModp = V3LinkDotIfaceCapture::findOwnerModule(m_scopep);
            AstClass* const classp = VN_CAST(m_scopeModp, Class);
            // Only resolve in specializations, as each is copied from its template
            if (!classp || classp->hasGParam()) return nullptr;
            return classp;
        }

        void visit(AstNode* nodep) override { iterateChildren(nodep); }
        void visit(AstPin* nodep) override {
            VL_RESTORER(m_inPin);
            VL_RESTORER(m_inDecl);
            VL_RESTORER(m_inDot);
            m_inPin = nodep->param();
            m_inDecl = false;  // Specialization consumes the override
            m_inDot = false;
            iterateChildren(nodep);
        }
        void visit(AstParseRef* nodep) override {
            iterateChildren(nodep);
            AstClass* const classp = inheritingClassp();
            if (!classp) return;
            // The member's declaration may itself use inherited names
            if (AstNode* const newp = m_processor.resolveInheritedParseRef(nodep, classp)) {
                iterate(newp);
            }
        }
        void visit(AstClassOrPackageRef* nodep) override {
            iterateChildren(nodep);
            AstNode* const targetp = nodep->classOrPackageNodep();
            if (AstTypedef* const tdefp = VN_CAST(targetp, Typedef)) {
                iterateTypedef(tdefp);
            } else if (AstParamTypeDType* const paramTypep = VN_CAST(targetp, ParamTypeDType)) {
                iterateParamType(paramTypep);
            }
        }
        void visit(AstDot* nodep) override {
            {
                VL_RESTORER(m_inDot);
                m_inDot = true;
                iterateChildren(nodep);
            }
            m_processor.resolveDotToTypedef(nodep);
        }
        void visit(AstNodeFTaskRef* nodep) override {
            iterateChildren(nodep);
            // A constant function call evaluates the body of the function
            AstNodeFTask* const taskp = nodep->taskp();
            if (taskp && firstReach(taskp)) iterateDecl(taskp, taskp);
        }
        void visit(AstRefDType* nodep) override {
            iterateChildren(nodep);
            if (AstClass* const classp = inheritingClassp()) {
                m_processor.resolveInheritedRefDType(nodep, classp, m_inDecl);
            }
            AstTypedef* const tdefp = nodep->typedefp();
            if (tdefp) {
                iterateTypedef(tdefp);
            } else if (AstParamTypeDType* const paramTypep
                       = VN_CAST(nodep->refDTypep(), ParamTypeDType)) {
                iterateParamType(paramTypep);
            }
            m_processor.resolveParamClassRefDType(nodep);
        }
        void visit(AstVarRef* nodep) override {
            iterateChildren(nodep);
            AstVar* const varp = nodep->varp();
            if (firstReach(varp)) {
                iterateDecl(varp, varp->subDTypep());
                const auto& deferredVarps = v3Global.rootp()->deferredParamVarps();
                if (varp->varType() == VVarType::LPARAM && deferredVarps.count(varp)) {
                    UASSERT_OBJ(varp->valuep(), varp, "VarRef should have non-null valuep");
                    iterateDecl(varp, varp->valuep());
                }
            }
        }

    public:
        DeferredResolverVisitor(ParamProcessor& processor, AstNode* rootp)
            : m_processor{processor}
            , m_scopep{rootp} {
            iterate(rootp);
        }
    };

    // Link a name in a parameter override of classp to a member classp inherits. Returns the
    // replacement reference, if any.
    AstNode* resolveInheritedParseRef(AstParseRef* nodep, AstClass* classp) {
        AstClass* memberClassp = nullptr;
        AstNode* const memberp = findClassMember(classp, nodep->name(), memberClassp /*ref*/);
        AstNode* newp = nullptr;
        if (VN_IS(memberp, ParamTypeDType) || VN_IS(memberp, Typedef)) {
            AstRefDType* const refp = new AstRefDType{nodep->fileline(), nodep->name()};
            linkClassType(refp, memberp, memberClassp);
            newp = refp;
        } else if (AstVar* const varp = VN_CAST(memberp, Var)) {
            newp = new AstVarRef{nodep->fileline(), varp, VAccess::READ};
        }
        if (!newp) return nullptr;
        nodep->replaceWith(newp);
        VL_DO_DANGLING(m_deleter.pushDeletep(nodep), nodep);
        return newp;
    }
    // Link a type in a parameter override of classp, or in a declaration the override uses,
    // to a type classp inherits.
    void resolveInheritedRefDType(AstRefDType* nodep, AstClass* classp, bool inDecl) {
        if (nodep->typedefp() || nodep->refDTypep() || nodep->typeofp() || nodep->classOrPackagep()
            || nodep->classOrPackageOpp()) {
            return;
        }
        AstClass* memberClassp = nullptr;
        AstNode* const memberp = findClassMember(classp, nodep->name(), memberClassp /*ref*/);
        linkClassType(nodep, memberp, memberClassp);
        // An override is consumed by specialization, but a declaration is kept, so V3WidthCommit
        // checks access to the typedef from the declaring class
        if (inDecl && nodep->typedefp()) {
            nodep->classOrPackagep(memberClassp);
            m_inheritedTypeRefs.emplace(nodep);
        }
    }

public:
    // Return the value registered for the defparam at path, or end() if none, or, for a copy (see
    // hierPinIfacep), if it may be replaced by one copyDefparams could not register
    decltype(m_defparamValues)::const_iterator registeredDefparam(const string& path) const {
        if (!m_copyOriginals.empty() && m_copyDefparamsUnknown.count(path)) {
            return m_defparamValues.end();
        }
        return m_defparamValues.find(path);
    }
    // A defparam at flp, in the instance at 'scope' of its module, gives the parameter at 'path'
    // this value. Of defparams of one parameter, the one last in the source text wins (IEEE
    // 1800-2023 23.10.1); of those in different files, the one registered last.
    void defparamValue(const string& path, AstNode* valuep, FileLine* flp, const string& scope) {
        m_deleter.pushDeletep(valuep);
        // Copies may use the value once no later defparam copyDefparams could not register
        const auto unknownIt = m_copyDefparamsUnknown.find(path);
        if (unknownIt != m_copyDefparamsUnknown.end() && !unknownIt->second->laterInSource(*flp)) {
            m_copyDefparamsUnknown.erase(unknownIt);
        }
        DefparamSetting setting{valuep, flp, defparamPath(scope), {}};
        const auto pair = m_defparamValues.emplace(path, setting);
        if (pair.second) return;
        DefparamSetting& settingr = pair.first->second;
        if (settingr.m_flp->laterInSource(*flp)) {
            settingr.m_loserps.push_back(valuep);
            return;
        }
        setting.m_loserps = std::move(settingr.m_loserps);
        setting.m_loserps.push_back(settingr.m_valuep);
        settingr = std::move(setting);
    }
    // The defparam at flp gave the value at path, of an instance under it
    void defparamValueSite(const string& path, FileLine* flp) {
        m_defparamValueSites.emplace_back(path, flp);
    }
    // Record a visit of a defparam V3LinkDot checks
    void defparamChecked(const AstDefParam* nodep, CheckedVisit&& visit) {
        const auto pair = m_defparamsChecked.emplace(
            nodep->fileline(), CheckedDefparam{nodep->sharedName(), nodep->rhsp(), {}});
        if (pair.second) m_defparamsCheckedOrder.push_back(nodep->fileline());
        pair.first->second.visits.push_back(std::move(visit));
    }
    // Add the instances below items of an instance at path to built
    static void addBuiltInstances(const AstNode* itemsp, const string& path,
                                  BuiltInstances& built) {
        for (const AstNode* nodep = itemsp; nodep; nodep = nodep->nextp()) {
            if (const AstCell* const cellp = VN_CAST(nodep, Cell)) {
                const auto pair = built.origNames.emplace(path + "." + cellp->name(),
                                                          cellp->modp()->origName());
                built.byModule[cellp->modp()->name()].push_back(&pair.first->first);
                addBuiltInstances(cellp->modp()->stmtsp(), pair.first->first, built);
            } else if (const AstGenBlock* const blockp = VN_CAST(nodep, GenBlock)) {
                addBuiltInstances(
                    blockp->itemsp(),
                    blockp->name().empty() ? path : path + "." + defparamBlockName(blockp->name()),
                    built);
            }
        }
    }
    // Return the instances built, from each top module, once all are
    const BuiltInstances& builtInstances() {
        if (m_builtp) return *m_builtp;
        m_builtp = std::make_unique<BuiltInstances>();
        for (const AstNodeModule* const modp : m_netlistp->modulespList()) {
            if (!modp->isTop() || VN_IS(modp, Package) || VN_IS(modp, Class)) continue;
            const auto pair = m_builtp->origNames.emplace(modp->name(), modp->origName());
            m_builtp->byModule[modp->name()].push_back(&pair.first->first);
            addBuiltInstances(modp->stmtsp(), modp->name(), *m_builtp);
        }
        for (const auto& itr : m_builtp->origNames) m_builtp->paths.push_back(&itr.first);
        std::sort(m_builtp->paths.begin(), m_builtp->paths.end(),
                  [](const string* ap, const string* bp) { return *ap < *bp; });
        return *m_builtp;
    }
    // Return whether a block or instance named name is built in the scope
    static bool defparamBlockBuilt(const string& scope, const string& name,
                                   const BuiltInstances& built) {
        const string blockPath = scope + "." + withoutIndices(name);
        if (built.origNames.count(blockPath)) return true;
        const std::vector<const string*>& instancePaths = built.paths;
        for (const string& below : {blockPath + ".", blockPath + "["}) {
            const auto it = std::lower_bound(
                instancePaths.begin(), instancePaths.end(), below,
                [](const string* pathp, const string& key) { return *pathp < key; });
            if (it != instancePaths.end() && (*it)->compare(0, below.size(), below) == 0) {
                return true;
            }
        }
        return false;
    }
    // Return the instance of the built instance the cell path names, found upwards from scope
    // as of a block or instance named as its first name, or the instance named as its module
    // by it (IEEE 1800-2023 23.8), as V3LinkDot's checkDefParamPath does before. Empty if
    // none, as V3LinkDot reports.
    static string defparamTarget(const string& scope, const string& cellPath,
                                 const BuiltInstances& built) {
        const size_t dotPos = cellPath.find('.');
        const string firstName = cellPath.substr(0, dotPos);
        const string rest = dotPos == string::npos ? "" : cellPath.substr(dotPos);
        std::vector<string> scopes;
        for (const string& name : VString::split(scope, '.')) {
            scopes.push_back(VString::dot(scopes.empty() ? "" : scopes.back(), ".", name));
        }
        for (auto it = scopes.crbegin(); it != scopes.crend(); ++it) {
            if (defparamBlockBuilt(*it, firstName, built)) {
                return built.origNames.count(*it + "." + cellPath) ? *it + "." + cellPath : "";
            }
            const auto origIt = built.origNames.find(*it);
            if (origIt != built.origNames.end() && origIt->second == firstName) {
                return built.origNames.count(*it + rest) ? *it + rest : "";
            }
        }
        return built.origNames.count(cellPath) ? cellPath : "";
    }
    // Report a defparam V3LinkDot checks that, from an instance of its module, names a built
    // parameter it did not set: its pin is on an instance it names from another, or, through
    // blocks sharing a name, on a block not built
    void checkCheckedDefparam(FileLine* flp, const CheckedDefparam& checked,
                              const BuiltInstances& built) const {
        for (const CheckedVisit& visit : checked.visits) {
            // A path from $root is checked once
            static const string rootScope;
            const auto it = built.byModule.find(visit.modName);
            std::vector<const string*> instances;
            if (visit.modName.empty()) {
                instances.push_back(&rootScope);
            } else if (it != built.byModule.end()) {
                instances = it->second;
            }
            // Its scope and value, as folded where its pin gave it, else as written
            const auto valueIt = m_defparamFolded.find(flp);
            const int scope = valueIt != m_defparamFolded.end() ? valueIt->second.first : 0;
            AstNode* const valuep = valueIt != m_defparamFolded.end() && valueIt->second.second
                                        ? valueIt->second.second
                                        : checked.valuep;
            for (const string* const instanceNamep : instances) {
                const string cellp = defparamTarget(defparamPath(*instanceNamep + visit.genHier),
                                                    visit.cellPath, built);
                if (cellp.empty()) continue;
                const auto setIt
                    = m_defparamTargets.find(sharedParamPath(cellp + "." + visit.paramName));
                // Set by it or a later one in its scope, or to its value
                if (setIt != m_defparamTargets.end()
                    && (setIt->second.scopes.count(scope)
                        || defparamValuesEqual(setIt->second.valuep, valuep))) {
                    continue;
                }
                if (setIt != m_defparamTargets.end()) {
                    if (!m_defparamTargetsDiffering.count(setIt->first)) {
                        flp->v3warn(E_UNSUPPORTED, differingUnsupported());
                    }
                    return;
                }
                if (checked.sharedName) {
                    flp->v3warn(E_UNSUPPORTED, sharedNameUnsupported());
                } else {
                    flp->v3warn(E_UNSUPPORTED,
                                "Unsupported: defparam with instance select naming "
                                "different instances from different instances of its "
                                "module");
                }
                return;
            }
        }
    }
    // The defparam at flp, in the instance instanceName of its module, gave the value at path
    void defparamInstanceValue(const string& path, FileLine* flp, const string& instanceName) {
        m_defparamInstanceValues.emplace_back(path, flp, instanceName);
    }

    // Find 'name' declared in classp or a class it extends, setting memberClassp to the declaring
    // class. V3LinkDot defers names inherited through a parameterized base until the base is
    // specialized, so each base is specialized on the way. Inherited parameters use the
    // specialized base (IEEE 1800-2023 8.25). With anyMember, also find nested classes. With
    // linkDotImports, find only what V3LinkDot imported, which excludes bases given parameters,
    // and specialize nothing.
    AstNode* findClassMember(AstClass* classp, const string& name, AstClass*& memberClassp,
                             bool anyMember = false, bool linkDotImports = false) {
        std::unordered_set<const AstClass*> visitedps;  // Stops on cyclic inheritance
        return findClassMember(classp, name, memberClassp, anyMember, linkDotImports, visitedps);
    }
    AstNode* findClassMember(AstClass* classp, const string& name, AstClass*& memberClassp,
                             bool anyMember, bool linkDotImports,
                             std::unordered_set<const AstClass*>& visitedps) {
        if (!visitedps.emplace(classp).second) return nullptr;
        if (AstNode* const memberp
            = anyMember ? classMember(classp, name) : m_memberMap.findMember(classp, name)) {
            memberClassp = classp;
            return memberp;
        }
        // Search the bases in order, as V3LinkDot imports them: an interface class may extend
        // several (IEEE 1800-2023 8.26), and implementing one inherits none of its names
        for (const AstClassExtends* const extendsp : classp->extendspList()) {
            if (extendsp->isImplements()) continue;
            AstClassRefDType* const baseRefp = classRefDTypeOfNode(extendsp->childDTypep());
            if (!baseRefp || (linkDotImports && baseRefp->paramsp())) continue;
            if (!linkDotImports && (baseRefp->paramsp() || baseRefp->classp()->hasGParam())) {
                // Specializing would delete references ParamVisitor queued in the parameters,
                // so the name is unknown until ParamVisitor has specialized the base
                if (baseRefp->paramsp() && classp == m_visitModp && m_visitBaseQueued) continue;
                if (!m_inheritBaseps.emplace(baseRefp).second) continue;
                VL_RESTORER(m_modp);
                nodeDeparam(baseRefp, baseRefp->classp(), classp, classp->someInstanceName());
                m_inheritBaseps.erase(baseRefp);
            }
            if (AstNode* const memberp = findClassMember(baseRefp->classp(), name, memberClassp,
                                                         anyMember, linkDotImports, visitedps)) {
                return memberp;
            }
        }
        return nullptr;
    }
    // Return the member of classp named name, or nullptr
    AstNode* classMember(const AstClass* classp, const string& name) {
        const auto pair = m_classMembers.emplace(classp, MembersByName{});
        MembersByName& membersr = pair.first->second;
        if (pair.second) {
            int paramNum = 0;
            for (AstNode* const itemp : classp->memberspList()) {
                membersr.emplace(itemp->name(), itemp);
                if (isGParamMember(itemp)) {
                    membersr.emplace("__paramNumber" + cvtToStr(++paramNum), itemp);
                }
            }
        }
        const auto it = membersr.find(name);
        return it == membersr.end() ? nullptr : it->second;
    }
    // Add the value parameters and local parameters of classp, then those V3LinkDot imported
    // from its bases, as V3LinkDot suggests them for a parameter it does not find
    void pushParamCandidates(const AstClass* classp, VSpellCheck& speller) {
        std::unordered_set<const AstClass*> visitedps;  // Stops on cyclic inheritance
        std::vector<const AstClass*> classps{classp};
        for (size_t i = 0; i < classps.size(); ++i) {
            if (!visitedps.emplace(classps[i]).second) continue;
            for (const AstNode* const itemp : classps[i]->memberspList()) {
                const AstVar* const varp = VN_CAST(itemp, Var);
                if (varp && varp->isParam()) speller.pushCandidate(varp->prettyName());
            }
            for (const AstClassExtends* const extendsp : classps[i]->extendspList()) {
                const AstClassRefDType* const baseRefp
                    = classRefDTypeOfNode(extendsp->childDTypep());
                if (!extendsp->isImplements() && baseRefp && !baseRefp->paramsp()) {
                    classps.push_back(baseRefp->classp());
                }
            }
        }
    }
    // Report the parameters of nodep, which names a type parameter, and remove them
    void reportTypeParamParams(AstClassOrPackageRef* nodep) {
        nodep->v3warn(E_UNSUPPORTED, "Unsupported: Parameter values on a type parameter used as a "
                                     "class scope: "
                                         << nodep->prettyNameQ() << ".");
        m_deleter.pushDeletep(nodep->paramsp()->unlinkFrBackWithNext());
    }
    // True if nodep is a parameter a pin can set
    static bool isGParamMember(const AstNode* nodep) {
        if (const AstVar* const varp = VN_CAST(nodep, Var)) return varp->isGParam();
        const AstParamTypeDType* const typep = VN_CAST(nodep, ParamTypeDType);
        return typep && typep->isGParam();
    }
    // The parameterized module a specialization was made from, or the module itself
    const AstNodeModule* templatep(const AstNodeModule* modp) const {
        while (true) {
            const auto it = m_cloneSources.find(modp);
            if (it == m_cloneSources.end()) return modp;
            modp = it->second;
        }
    }
    bool isInheritedTypeRef(const AstRefDType* refp) const {
        return m_inheritedTypeRefs.count(refp);
    }

    void visitModp(const AstNodeModule* modp) {
        m_visitModp = modp;
        m_visitBaseQueued = false;
        clearSearched();
    }
    // Forget what searches found, as the module visited changes
    void clearSearched() {
        m_enumps.clear();
        m_finalps.clear();
        m_containerFinalps.clear();
    }
    // ParamVisitor starts visiting m_visitModp's body, which may change it
    void visitModpBody() {
        m_scopeItems.erase(m_visitModp);
        m_defParams.erase(m_visitModp);
        clearSearched();
        m_visitItemBlocks.clear();
        m_bodyCopyModps.clear();
        m_visitCells = false;
    }
    // ParamVisitor starts specializing m_visitModp's cells, so its items are all recorded
    void visitModpCells() { m_visitCells = true; }
    void visitBaseQueued(bool flag) { m_visitBaseQueued = flag; }

    // Return whether two defparam values are identical once folded: the same constant, of a
    // similar type, bit for bit and with the same flags (a real by its bits). Values written
    // differently may give the parameter different types, or only some instances the same value.
    static bool defparamValuesEqual(const AstNode* ap, const AstNode* bp) {
        const AstConst* const aConstp = VN_CAST(ap, Const);
        const AstConst* const bConstp = VN_CAST(bp, Const);
        if (!aConstp || !bConstp) return false;
        const V3Number& aNum = aConstp->num();
        const V3Number& bNum = bConstp->num();
        if (aNum.isDouble() != bNum.isDouble() || aNum.isString() != bNum.isString()
            || aNum.isSigned() != bNum.isSigned() || aNum.width() != bNum.width()
            || aNum.sized() != bNum.sized() || aNum.autoExtend() != bNum.autoExtend()
            || aNum.isNull() != bNum.isNull() || aNum.isFromString() != bNum.isFromString()
            || aNum.is1Step() != bNum.is1Step()
            || !aConstp->dtypep()->similarDType(bConstp->dtypep())) {
            return false;
        }
        if (aNum.isDouble()) {
            const double aValue = aNum.toDouble();
            const double bValue = bNum.toDouble();
            return std::memcmp(&aValue, &bValue, sizeof(double)) == 0;
        }
        return aNum.isCaseEq(bNum);
    }
    static const char* differingUnsupported() {
        return "Unsupported: defparam with instance select to a parameter that another defparam "
               "sets to a different value";
    }
    static const char* sharedNameUnsupported() {
        return "Unsupported: defparam with instance select through generate blocks of the same"
               " name, naming no instance built";
    }
    // Return the path that stands for the "instance.parameter" path in the defparam records:
    // the path of the first instance of each copy shared above the instance. The instance's own
    // parameters are recorded under its own path, see checkDefparamPins.
    string sharedParamPath(const string& path) const {
        const std::deque<string> names = VString::split(path, '.');
        string result;
        for (size_t i = 0; i < names.size(); ++i) {
            result = VString::dot(result, ".", names[i]);
            if (i + 2 >= names.size()) continue;
            const auto it = m_sharedInstancePaths.find(result);
            if (it != m_sharedInstancePaths.end()) result = it->second;
        }
        return result;
    }
    // Report defparams whose path named no instance once generate loops were elaborated
    void checkUnmatchedDefparams() {
        // A defparam setting an instance of a shared copy other than its first names an
        // instance, as an equal defparam sets the parameter of the first
        for (const auto& site : m_defparamValueSites) {
            if (m_defparamTargets.count(sharedParamPath(site.first))) {
                m_defparamsMatched.emplace(site.second);
            }
        }
        // A defparam for an instance under it naming one in some instances of its module only,
        // e.g. a loop iteration that only some have (IEEE 1800-2023 23.6)
        for (const auto& site : m_defparamInstanceValues) {
            if (m_defparamTargets.count(sharedParamPath(std::get<0>(site)))) continue;
            if (!m_defparamsMatched.count(std::get<1>(site))) continue;  // Reported below
            if (m_defparamsSharedName.count(std::get<1>(site))) {
                std::get<1>(site)->v3warn(E_UNSUPPORTED, sharedNameUnsupported());
                continue;
            }
            std::get<1>(site)->v3error("In defparam, the path names no instance from instance "
                                       << AstNode::prettyNameQ(std::get<2>(site))
                                       << " (IEEE 1800-2023 23.6)");
        }
        for (FileLine* const flp : m_defparamsCheckedOrder) {
            checkCheckedDefparam(flp, m_defparamsChecked.at(flp), builtInstances());
        }
        m_builtp.reset();
        // A defparam selecting generate loop iterations, in code not built, set a parameter
        // of an instance built. Built, it would be in a generate block, setting a parameter
        // outside it (IEEE 1800-2023 23.10.1).
        std::unordered_set<const FileLine*> unbuiltFlps;
        for (FileLine* const flp : m_defparamSelectPins) {
            if (m_defparamsChecked.count(flp) || !unbuiltFlps.emplace(flp).second) continue;
            flp->v3warn(E_UNSUPPORTED, "Unsupported: defparam in code not built, setting a "
                                       "parameter of an instance that is built");
        }

        // E.g. a loop index outside the loop's range. Mark each reported, to report it once.
        for (FileLine* const flp : m_defparamsSeen) {
            if (m_defparamsChecked.count(flp)) continue;
            if (!m_defparamsMatched.emplace(flp).second) continue;
            // The block found before generate blocks were built may not be the one built
            if (m_defparamsSharedName.count(flp)) {
                flp->v3warn(E_UNSUPPORTED, sharedNameUnsupported());
                continue;
            }
            flp->v3error("In defparam, the path names no instance");
        }
    }
    // Visitor retargeting the references of one module captured through a path to one cell.
    // Only links of the references change, not the tree, so it iterates as a const visitor.
    class ParamIfaceRefRetargetVisitor final : public VNVisitorConst {
        const AstNodeModule* const m_modp;  // Module whose references are retargeted
        const string m_cellKey;  // V3LinkDotIfaceCapture::cellPathKey of the cell

        void visit(AstNodeModule* nodep) override {
            // A nested class owns its references
            if (nodep == m_modp) iterateChildrenConst(nodep);
        }
        void visit(AstRefDType* nodep) override {
            const VIfaceCaptureTag* const tagp = nodep->captureTagp();
            if (tagp && V3LinkDotIfaceCapture::cellPathKey(tagp->m_cellPath) == m_cellKey
                && tagp->m_capturedInName == m_modp->origName()) {
                // Per reference, as a generate block may have its own instance of that name
                AstNodeModule* const targetModp
                    = V3LinkDotIfaceCapture::followCellPathAt(nodep, tagp->m_cellPath);
                if (targetModp && !targetModp->dead() && !targetModp->parameterizedTemplate()
                    && V3LinkDotIfaceCapture::retargetRefToModule(nodep, targetModp)) {
                    UINFO(9,
                          "retargetIfaceRefs: " << nodep << " -> " << targetModp->prettyNameQ());
                }
            }
            iterateChildrenConst(nodep);
        }
        void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    public:
        ParamIfaceRefRetargetVisitor(AstNodeModule* modp, const string& cellName)
            : m_modp{modp}
            , m_cellKey{V3LinkDotIfaceCapture::cellPathKey(cellName)} {
            iterateConst(modp);
        }
    };

    // The modport named 'name' among the statements of 'modp', or nullptr
    static AstModport* findModport(const AstNodeModule* modp, const string& name) {
        for (AstNode* stmtp = modp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            AstModport* const modportp = VN_CAST(stmtp, Modport);
            if (modportp && modportp->name() == name) return modportp;
        }
        return nullptr;
    }
    // The cell named 'name' among the statements of 'modp', or nullptr
    static AstCell* findCell(const AstNodeModule* modp, const string& name) {
        for (AstNode* stmtp = modp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            AstCell* const cellp = VN_CAST(stmtp, Cell);
            if (cellp && cellp->name() == name) return cellp;
        }
        return nullptr;
    }
    // Specialize interface instance 'cellp' of module 'parentModp' now, unless it is already.
    // Only one whose parameter values are all constants, so is specialized the same in every
    // copy of 'parentModp'. Return whether it is specialized.
    bool specializeConstIfaceCell(AstCell* cellp, AstNodeModule* parentModp) {
        if (!cellp->paramsp()) return true;
        for (const AstPin* const pinp : cellp->paramspList()) {
            if (pinp->exprp() && !VN_IS(pinp->exprp(), Const)) return false;
        }
        AstNodeModule* const srcModp = cellp->modp();
        {
            VL_RESTORER(m_modp);
            nodeDeparam(cellp, srcModp, parentModp, parentModp->someInstanceName());
        }
        if (V3LinkDotIfaceCapture::enabled() && cellp->modp() != srcModp) {
            retargetIfaceRefs(parentModp, cellp->name());
        }
        return !cellp->paramsp();
    }
    // Specializes interface instance 'cellp' of module 'parentModp' now, if it can be; returns
    // whether it is specialized
    using IfaceSpecializer = std::function<bool(AstCell* cellp, AstNodeModule* parentModp)>;
    // The specializer of only the instances whose parameter values are all constants
    IfaceSpecializer constIfaceSpecializer() {
        return [this](AstCell* cellp, AstNodeModule* parentModp) {
            return specializeConstIfaceCell(cellp, parentModp);
        };
    }
    // ParamVisitor's specializer, also of the instances of the module it visits
    IfaceSpecializer m_ifaceSpecializer;
    void ifaceSpecializer(const IfaceSpecializer& specializer) {
        m_ifaceSpecializer = specializer;
    }
    // Link each type query in 'valuep', or in a parameter, a variable's type, a typedef or a
    // function it reads, of a member of an interface instance of module 'parentModp', to the
    // declaration of the instance's specialization, as V3LinkDot links it once the instance
    // is specialized; 'specializer' specializes the instances on its path first. Folding the
    // value reads the declaration now, and widthing it in the interface the instance is
    // specialized from would size it in every specialization of that interface made after. One
    // that cannot be linked so leaves that interface unaltered for them, and is reported, unless
    // evaluated for a copy (see copyModp), which is left to its turn instead.
    void linkIfaceTypeQueries(AstNode* valuep, AstNodeModule* parentModp,
                              const IfaceSpecializer& specializer) {
        // Most modules have no such query at all; find out once, by a walk of the module
        const auto pair = m_typeQueryXRefMods.emplace(parentModp, false);
        if (pair.second) {
            pair.first->second = parentModp->exists([](const AstAttrOf* attrp) {
                return attrp->attrType().isTypeQuery() && attrp->fromp()
                       && attrp->fromp()->exists([](const AstVarXRef*) { return true; });
            });
        }
        if (!pair.first->second) return;
        std::vector<AstVarXRef*> xrefps;
        std::unordered_set<const AstNode*> visited;
        std::vector<AstNode*> pending{valuep};
        while (!pending.empty()) {
            AstNode* const itemp = pending.back();
            pending.pop_back();
            if (!itemp || !visited.insert(itemp).second) continue;
            itemp->foreach([&](AstNode* np) {
                if (const AstAttrOf* const attrp = VN_CAST(np, AttrOf)) {
                    if (attrp->attrType().isTypeQuery() && attrp->fromp()) {
                        attrp->fromp()->foreach(
                            [&](AstVarXRef* xrefp) { xrefps.push_back(xrefp); });
                    }
                } else if (const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef)) {
                    if (const AstVar* const varp = refp->varp()) {
                        if (varp->isParam()) pending.push_back(varp->valuep());
                        pending.push_back(varp->subDTypep());
                    }
                } else if (const AstRefDType* const refp = VN_CAST(np, RefDType)) {
                    if (refp->typedefp()) pending.push_back(refp->typedefp()->subDTypep());
                } else if (const AstNodeFTaskRef* const refp = VN_CAST(np, NodeFTaskRef)) {
                    pending.push_back(refp->taskp());
                }
            });
        }
        for (AstVarXRef* const xrefp : xrefps) {
            if (xrefp->dotted().empty()) continue;
            const std::deque<string> names = VString::split(xrefp->dotted(), '.');
            AstCell* cellp = findCell(parentModp, names.front());
            if (!cellp || !VN_IS(cellp->modp(), Iface)) continue;
            AstNodeModule* modp = parentModp;
            bool path = true;  // Each name an interface instance, or a modport of the one before
            bool specialized = true;
            for (size_t i = 0; i < names.size() && path && specialized; ++i) {
                if (i && findModport(modp, names[i])) continue;  // Its instance's declarations
                if (i) cellp = findCell(modp, names[i]);
                path = cellp && VN_IS(cellp->modp(), Iface);
                if (path) {
                    if (isUnspecialized(cellp->modp())) { keepOriginal(cellp->modp()); }
                    specialized = specializer(cellp, modp);
                    modp = cellp->modp();
                }
            }
            // Through another item, as a generate block, it is left as it is
            AstVar* varp = nullptr;
            for (AstNode* stmtp = path && specialized ? modp->stmtsp() : nullptr; stmtp;
                 stmtp = stmtp->nextp()) {
                AstVar* const candp = VN_CAST(stmtp, Var);
                if (candp && candp->name() == xrefp->name()) varp = candp;
            }
            if (varp) {
                xrefp->varp(varp);
            } else if (path && !specialized && m_copyOriginals.empty()) {
                xrefp->v3warn(E_UNSUPPORTED, "Unsupported: Type query of a member of an interface "
                                             "instance that cannot be specialized yet: "
                                                 << xrefp->prettyNameQ() << ".");
            }
        }
    }
    // After an interface cell inside parentModp has been deparameterized
    // (rewired from template to clone), retarget REFDTYPEs that still
    // reference the old template's types so that $bits(iface_typedef)
    // evaluates with the clone's widths.
    void retargetIfaceRefs(AstNodeModule* parentModp, const string& cellName) {
        // Most cells have no captured references; skip walking the module for them. The walk
        // per cell with them is quadratic in the number of such cells, as references to an
        // interface instance's types through the instance are a rare extension.
        if (!V3LinkDotIfaceCapture::hasCapture(parentModp, cellName)) return;
        ++m_statRetargetWalks;
        ParamIfaceRefRetargetVisitor{parentModp, cellName};
    }

    // Resolve deferred class-scoped values and types reachable from rootp. In
    // addition to AST children, follow typedefs, parameter types, deferred
    // localparam values, and referenced-variable dtypes. This makes the walk
    // independent of the particular dtype wrappers around a RefDType.
    void resolveDeferredDotsReachableFrom(AstNode* rootp, AstNodeModule* modp) {
        VL_RESTORER(m_modp);
        m_modp = modp;
        DeferredResolverVisitor{*this, rootp};
    }

    // Record a named item of the module ParamVisitor visits, in generate block blockp if not null
    void visitScopeItem(AstNode* itemp, const AstGenBlock* blockp) {
        const AstNode* const scopep = blockp ? static_cast<const AstNode*>(blockp) : m_visitModp;
        scopeItems(scopep)[itemp->name()] = itemp;
        if (blockp) m_visitItemBlocks.emplace(itemp, blockp);
    }
    // Return the specialization of the interface of the instance named by the reference
    // 'dotted.name' used as an interface port actual of cellp, e.g. '.bus(h.b)'
    // (IEEE 1800-2023 25.3), or nullptr if not found below the current module. For a plain
    // reference, localVarp is the variable it refers to. The instances on its path may be
    // specialized only after the current module's cells, so specialize copies of them instead,
    // creating the modules the instances themselves get in their own turn.
    AstIface* hierPinIfacep(const AstNode* cellp, const string& dotted, const string& name,
                            const AstVar* localVarp) {
        if (m_copyOriginals.empty()) {
            m_copyStopped = false;  // Resolving a new actual
        } else {
            const auto it = m_copyOriginals.find(cellp);
            UASSERT_OBJ(it != m_copyOriginals.end(), cellp, "Resolving for a cell not a copy");
            cellp = it->second;  // In the scope of its original
        }
        // The first name is declared in the module or in an enclosing generate block, the
        // innermost declaring it (IEEE 1800-2023 23.9). Scopes, innermost first, with their
        // instance names.
        std::vector<std::pair<const AstNode*, string>> scopes;
        for (auto it = m_visitItemBlocks.find(cellp); it != m_visitItemBlocks.end();
             it = m_visitItemBlocks.find(it->second)) {
            scopes.emplace_back(it->second, "");
        }
        scopes.emplace_back(m_modp, m_modp->someInstanceName());
        for (size_t i = scopes.size() - 1; i-- > 0;) {
            scopes[i].second = scopes[i + 1].second + "." + scopes[i].first->prettyName();
        }
        std::deque<string> names = VString::split(dotted, '.');
        names.push_back(name);
        AstNode* itemp = nullptr;
        string instanceName;
        for (const std::pair<const AstNode*, string>& scope : scopes) {
            itemp = findItem(scope.first, names.front());
            instanceName = scope.second;
            if (itemp) break;
        }
        // A plain reference is to a variable of this module, else e.g. a hierarchical modport
        if (localVarp && itemp != localVarp) return nullptr;
        AstNodeModule* modp = m_modp;
        for (size_t i = 0;; ++i) {
            // Find the module names[i], itemp, refers to
            AstCell* pathCellp = VN_CAST(itemp, Cell);
            if (const AstVar* const varp = VN_CAST(itemp, Var)) {
                // The caller found the actual is an interface, and the path is of linked scopes
                const AstIfaceRefDType* const irefp
                    = VN_AS(arraySubDTypeDeepp(varp->subDTypep()), IfaceRefDType);
                pathCellp = irefp->cellp();  // An interface instance's variable
                if (!pathCellp) modp = irefp->ifacep();  // An interface port, already specialized
            } else if (!pathCellp) {
                return nullptr;  // Not below this module
            }
            if (pathCellp) {
                modp = copyModp(pathCellp, modp, instanceName);
                if (!modp) {
                    m_copyStopped = true;
                    return nullptr;
                }
                instanceName += "." + pathCellp->name();
            }
            if (i + 1 == names.size()) return VN_AS(modp, Iface);
            itemp = findItem(modp, names[i + 1]);
        }
    }
    // Return the module a copy of cellp, in containerp, specializes to, or nullptr if not
    // resolved. Memoized, as several references may pass through an instance.
    AstNodeModule* copyModp(AstCell* cellp, AstNodeModule* containerp,
                            const string& instanceName) {
        std::unordered_map<string, AstNodeModule*>& modps
            = (m_visitCells ? m_copyModps : m_bodyCopyModps)[cellp];
        const auto found = modps.find(instanceName);
        if (found != modps.end()) return found->second;
        // Interface port actuals referring to each other through their instances, so
        // specialized with default interfaces, or a path too deep to resolve within the stack:
        // leave all of them to their turn. The instances on a path too deep are also left to
        // their turn when reached later by a shorter path.
        if (m_copiedCells.count(cellp) || m_copiedCells.size() >= COPY_DEPTH_MAX) return nullptr;
        // Specialized already in its turn, e.g. earlier among the cells of the current module
        if (m_specializedCells.count({cellp, cellp->modp()})) {
            modps.emplace(instanceName, cellp->modp());
            return cellp->modp();
        }
        // Its type queries of members of interface instances of containerp read their
        // specializations, as when containerp is reached (see linkIfaceTypeQueries)
        for (AstPin* const pinp : cellp->paramspList()) {
            if (pinp->exprp()) {
                linkIfaceTypeQueries(pinp->exprp(), containerp, constIfaceSpecializer());
            }
        }
        ParamDeps deps;
        if (paramsReferToTemplate(cellp, containerp, deps)) {
            modps.emplace(instanceName, nullptr);
            return nullptr;
        }
        // Evaluating the copy in containerp, a module not specialized yet used with its
        // defaults, changes it, so keep the original to specialize it from, as for classes
        if (containerp != m_visitModp && containerp->hasGParam()) keepOriginal(containerp);
        // Its types are sized for the copy, in place as for a module used with its defaults, also
        // if it was specialized already
        const bool templ = containerp->parameterizedTemplate();
        containerp->parameterizedTemplate(false);
        evaluateParams(deps);
        copyDefparams(containerp, instanceName);
        AstCell* const copyp = cellp->cloneTree(false);
        m_copyOriginals.emplace(copyp, cellp);
        m_copiedCells.emplace(cellp);
        const size_t namesSize = m_copyInstanceNames.size();
        bool stopped = false;
        {
            VL_RESTORER(m_modp);
            VL_RESTORER(m_copyStopped);
            m_copyStopped = false;
            nodeDeparam(copyp, cellp->modp(), containerp, instanceName);
            stopped = m_copyStopped;
        }
        if (templ) containerp->parameterizedTemplate(true);
        // Restore the instance names, as a cell being specialized may still use them
        while (m_copyInstanceNames.size() > namesSize) {
            m_copyInstanceNames.back().first->someInstanceName(m_copyInstanceNames.back().second);
            m_copyInstanceNames.pop_back();
        }
        m_copiedCells.erase(cellp);
        m_copyOriginals.erase(copyp);
        // Also if not resolved, as the instance would not be resolved again
        AstNodeModule* const modp = stopped ? nullptr : copyp->modp();
        VL_DO_DANGLING(m_deleter.pushDeletep(copyp), copyp);
        modps.emplace(instanceName, modp);
        return modp;
    }
    // Whether 'modp' is a definition as written: no specialization, as default clones keep the
    // definition's name, nor renamed as one
    bool isUnspecialized(const AstNodeModule* modp) const {
        return modp->name() == modp->origName() && !m_cloneSources.count(modp);
    }
    // Keep a copy of modp, not specialized yet, to specialize it from, see deepCloneModule
    void keepOriginal(AstNodeModule* modp) {
        if (modp->user3p()) return;
        AstNodeModule* const origp = cloneModule(modp);
        m_deleter.pushDeletep(origp);
        // Types of the copy, so a default clone made from it maps the template's (see
        // m_defaultCloneTypes), while clonep() is valid
        modp->foreach([&](AstNode* np) {
            if (!VN_IS(np, NodeDType) && !VN_IS(np, Typedef)) return;
            if (AstNode* const copyp = np->clonep()) m_originalTypes.emplace(np, copyp);
        });
        modp->user3p(origp);
        storeOriginalParams(origp);
        recordOriginalIrefs(modp);
    }
    // Link the interface references of modp to those of the copy just made of it in user3p. The
    // link is kept on the reference, not keyed by its address, as a reference may be deleted and
    // another made at its address.
    void recordOriginalIrefs(AstNodeModule* modp) {
        modp->foreach([](AstIfaceRefDType* irefp) { irefp->user3p(irefp->clonep()); });
    }
    // Register the values of the defparams of containerp, for its instance instanceName, if not
    // visited yet, so the copies of the instances they set get them. Not those evaluating items
    // of a module not specialized yet, see refersToTemplate.
    void copyDefparams(const AstNodeModule* containerp, const string& instanceName) {
        if (containerp == m_visitModp) return;  // Registered when visited
        if (!m_copyDefparamScopes[containerp].emplace(instanceName).second) return;
        for (const AstDefParam* const defParamp : defParams(containerp)) {
            const AstVarXRef* const targetp = VN_AS(defParamp->targetp(), VarXRef);
            const string path
                = defparamPath(instanceName + "." + targetp->dotted()) + "." + targetp->name();
            ParamDeps deps;
            if (!refersToTemplate({defParamp->rhsp()}, containerp, deps)) {
                evaluateParams(deps);
                // As when visited, see defparamValue
                defparamValue(path, defParamp->rhsp()->cloneTree(false), defParamp->fileline(),
                              instanceName);
            } else {
                // Maybe replacing it too, so copies do not use that value
                FileLine*& unknownFlpr = m_copyDefparamsUnknown[path];
                if (!unknownFlpr || !unknownFlpr->laterInSource(*defParamp->fileline())) {
                    unknownFlpr = defParamp->fileline();
                }
            }
        }
    }
    // Return the defparams of modp, found once until it is visited
    const std::vector<AstDefParam*>& defParams(const AstNodeModule* modp) {
        const auto pair = m_defParams.emplace(modp, std::vector<AstDefParam*>{});
        if (pair.second) {
            uint64_t scanned = 0;
            collectDefParams(modp->stmtsp(), pair.first->second, scanned);
            V3Stats::addStatSum("Param, Defparam statements scanned", scanned);
        }
        return pair.first->second;
    }
    static void collectDefParams(AstNode* stmtsp, std::vector<AstDefParam*>& defParamsr,
                                 uint64_t& scannedr) {
        for (AstNode* const nodep : VNList<AstNode>{stmtsp}) {
            ++scannedr;
            if (AstDefParam* const defParamp = VN_CAST(nodep, DefParam)) {
                if (!defParamp->checkTarget() && !defParamp->valueCheck()) {
                    defParamsr.push_back(defParamp);
                }
            } else if (const AstGenBlock* const blockp = VN_CAST(nodep, GenBlock)) {
                // Unnamed, so in this scope, as in ParamVisitor::iterateDefParams
                if (blockp->name().empty()) {
                    collectDefParams(blockp->itemsp(), defParamsr, scannedr);
                }
            }
        }
    }
    // Return whether evaluating the parameter values of cellp, in containerp, could evaluate in
    // place, so change for all its specializations, items of a module not specialized yet, other
    // than containerp, e.g. of an instance or interface port in it
    bool paramsReferToTemplate(AstCell* cellp, const AstNodeModule* containerp, ParamDeps& depsr) {
        std::vector<AstNode*> work;
        for (AstPin* const pinp : cellp->paramspList()) work.push_back(pinp);
        return refersToTemplate(work, containerp, depsr);
    }
    // The same for evaluating the nodes in work in containerp. Record in depsr what they refer
    // to, also through each other, to evaluate the parameters among them in turn.
    bool refersToTemplate(const std::vector<AstNode*>& roots, const AstNodeModule* containerp,
                          ParamDeps& depsr) {
        depsr.m_roots.insert(depsr.m_roots.end(), roots.begin(), roots.end());
        TemplateSearch search{*this, containerp, depsr};
        for (AstNode* const rootp : roots) search.m_work.push_back({rootp, containerp, false});
        const bool found = search.run();
        V3Stats::addStatSum("Param, Template references searched", search.m_searched);
        if (!found) search.recordFinal();
        return found;
    }
    // Search of the items parameter values refer to, see refersToTemplate
    struct TemplateSearch final {
        // An item to search
        struct Item final {
            AstNode* m_nodep;  // The item
            const AstNodeModule* m_modp;  // Module it is in
            bool m_final;  // Whether m_modp's items are final for it, see defaultIfacePort
        };
        // An enum item referred to, its enum found once nothing else is left to search
        struct EnumRef final {
            Item m_item;  // Item referring to it
            const AstEnumItemRef* m_refp;  // The reference
        };
        ParamProcessor& m_proc;  // The processor
        const AstNodeModule* const m_containerp;  // Module the values are evaluated in
        ParamDeps& m_deps;  // What the values refer to
        std::vector<Item> m_work;  // Items left to search
        std::vector<EnumRef> m_enumRefs;  // Enum items left to find the enums of
        std::unordered_set<const AstNode*> m_visited;  // Items searched or to search
        // Items with a reference into a module not specialized yet, allowed only in this search
        std::unordered_set<const AstNode*> m_contextualps;
        uint64_t m_searched = 0;  // Nodes searched and enum items passed, for statistics
        TemplateSearch(ParamProcessor& proc, const AstNodeModule* containerp, ParamDeps& deps)
            : m_proc{proc}
            , m_containerp{containerp}
            , m_deps{deps} {}
        // Return whether something found refers into a module not specialized yet
        bool run() {
            while (!m_work.empty() || !m_enumRefs.empty()) {
                if (m_work.empty()) {
                    // Last, as finding the enum of an item walks its earlier items, and a
                    // search left to its turn need not find it
                    const EnumRef enumRef = m_enumRefs.back();
                    m_enumRefs.pop_back();
                    if (addEnum(enumRef.m_item, enumRef.m_refp)) return true;
                    continue;
                }
                const Item item = m_work.back();
                m_work.pop_back();
                m_deps.m_targets[item.m_nodep];  // Even if referring to nothing
                // A value not linked yet referred to, e.g. of a class, is evaluated later by
                // ParamVisitor, so left to the instance's turn
                const bool referred = m_visited.count(item.m_nodep);
                const bool found = item.m_nodep->exists([&](AstNode* itemp) {
                    ++m_searched;
                    return searchRef(item, itemp, referred);
                });
                if (found) return true;
            }
            return false;
        }
        // Return whether the reference itemp, in item, refers into a module not specialized yet
        bool searchRef(const Item& item, AstNode* itemp, bool referred) {
            AstNode* targetp = nullptr;
            const AstNodeModule* ownerp = item.m_modp;  // Module targetp is in
            if (const AstVarXRef* const refp = VN_CAST(itemp, VarXRef)) {
                // Into a generate block, so possibly not resolved
                if (!refp->varp() || refp->containsGenBlock()) return true;
                ownerp = m_proc.pathModp(item.m_modp, refp->dotted(), refp->varp());
                if (!ownerp) return true;  // E.g. upwards
                // Final for this reference only, as another may be through an instance of the
                // same module with parameters
                const bool finalItems = ownerp->hasGParam();
                if (finalItems) {
                    if (!m_proc.defaultIfacePort(refp, item.m_modp, m_containerp, ownerp)) {
                        return true;
                    }
                    m_contextualps.emplace(item.m_nodep);
                }
                // Evaluated where possibly referring back, e.g. circularly
                if (refp->varp()->isParam() && !VN_IS(refp->varp()->valuep(), Const)) {
                    return true;
                }
                m_deps.m_targets[item.m_nodep].push_back(refp->varp());
                if (m_visited.emplace(refp->varp()).second) {
                    m_work.push_back({refp->varp(), ownerp, finalItems});
                }
                return false;
            }
            if (const AstVarRef* const refp = VN_CAST(itemp, VarRef)) {
                targetp = refp->varp();
                if (refp->classOrPackagep()) ownerp = refp->classOrPackagep();
            } else if (AstRefDType* const refp = VN_CAST(itemp, RefDType)) {
                if (refp->typeofp()) return false;  // The type of an expression, below
                // A typedef, else e.g. a type parameter
                targetp = refp->typedefp();
                if (!targetp) targetp = refp->refDTypep();
                if (refp->classOrPackagep()) {
                    ownerp = refp->classOrPackagep();
                } else if (const VIfaceCaptureTag* const tagp
                           = V3LinkDotIfaceCapture::captureTag(refp)) {
                    // Of an interface port or instance, e.g. not specialized yet
                    ownerp = m_proc.pathModp(item.m_modp, tagp->m_cellPath, targetp);
                    if (!ownerp) return true;
                }
            } else if (const AstEnumItemRef* const refp = VN_CAST(itemp, EnumItemRef)) {
                // Its enum, as its base type gives the item's value its type; that of a sized
                // item is its type
                if (!refp->itemp()->didWidth()) {
                    m_enumRefs.push_back({item, refp});
                    return false;
                }
                return addEnum(item, refp);
            } else if (const AstNodeFTaskRef* const refp = VN_CAST(itemp, NodeFTaskRef)) {
                // Also through its body; a built-in method, e.g. of a string, has none
                targetp = refp->taskp();
                if (!targetp) return false;
                if (refp->classOrPackagep()) ownerp = refp->classOrPackagep();
            } else {
                return referred && VN_IS(itemp, Dot);
            }
            if (!targetp) return true;  // Not linked yet, e.g. a type of a class
            return addTarget(item, targetp, ownerp);
        }
        // Return whether the enum of refp, in item, is in a module not specialized yet
        bool addEnum(const Item& item, const AstEnumItemRef* refp) {
            AstEnumItem* const enumItemp = refp->itemp();
            AstNode* const enump = enumItemp->didWidth() ? enumItemp->dtypep()
                                                         : m_proc.enumOf(enumItemp, m_searched);
            const AstNodeModule* ownerp = item.m_modp;
            if (refp->classOrPackagep()) {
                ownerp = refp->classOrPackagep();
            } else if (!refp->dotted().empty()) {
                // Declared by a typedef, as reached through a scope
                ownerp = m_proc.pathModp(item.m_modp, refp->dotted(), enump->backp());
                if (!ownerp) return true;
            }
            return addTarget(item, enump, ownerp);
        }
        // Return whether targetp, referred to from item, is in ownerp, a module not specialized
        // yet, else add it to search
        bool addTarget(const Item& item, AstNode* targetp, const AstNodeModule* ownerp) {
            const bool finalItems = item.m_final && ownerp == item.m_modp;
            if (ownerp->hasGParam()) {
                if (ownerp != m_proc.m_visitModp && ownerp != m_containerp && !finalItems) {
                    return true;
                }
                m_contextualps.emplace(item.m_nodep);
            }
            // A sized type, e.g. an enum sized when another copy was evaluated, is final, as
            // is an item found final by an earlier search
            if (VN_IS(targetp, NodeDType) && targetp->didWidth()) return false;
            if (m_proc.isFinal(targetp, m_containerp)) return false;
            m_deps.m_targets[item.m_nodep].push_back(targetp);
            if (m_visited.emplace(targetp).second) m_work.push_back({targetp, ownerp, finalItems});
            return false;
        }
        // Record the items found final, as they refer only to final items and to no parameter
        // to evaluate, for later searches, e.g. a function referred to from many paths: those
        // referring into a module not specialized yet only for later searches in m_containerp
        void recordFinal() {
            // Items each searched item is referred to from, to propagate in linear time
            std::unordered_map<const AstNode*, std::vector<const AstNode*>> referrers;
            for (const AstNode* const nodep : m_visited) {
                for (const AstNode* const targetp : m_deps.m_targets[nodep]) {
                    referrers[targetp].push_back(nodep);
                }
            }
            // Propagate from each seed to all items referring to it, transitively
            const auto propagate = [&](std::unordered_set<const AstNode*>& setr) {
                std::vector<const AstNode*> todo{setr.begin(), setr.end()};
                while (!todo.empty()) {
                    const AstNode* const nodep = todo.back();
                    todo.pop_back();
                    for (const AstNode* const referrerp : referrers[nodep]) {
                        if (setr.emplace(referrerp).second) todo.push_back(referrerp);
                    }
                }
            };
            std::unordered_set<const AstNode*>
                unknownps;  // Items referring to a value to evaluate
            for (const AstNode* const nodep : m_visited) {
                const AstVar* const varp = VN_CAST(nodep, Var);
                if (varp && varp->isParam() && !VN_IS(varp->valuep(), Const)) {
                    unknownps.emplace(nodep);
                }
            }
            propagate(unknownps);
            propagate(m_contextualps);
            for (const AstNode* const nodep : m_visited) {
                if (unknownps.count(nodep)) continue;
                if (m_contextualps.count(nodep)) {
                    m_proc.m_containerFinalps[m_containerp].emplace(nodep);
                } else {
                    m_proc.m_finalps.emplace(nodep);
                }
            }
        }
    };
    // Return whether nodep was found final, see TemplateSearch::recordFinal
    bool isFinal(const AstNode* nodep, const AstNodeModule* containerp) const {
        if (m_finalps.count(nodep)) return true;
        const auto it = m_containerFinalps.find(containerp);
        return it != m_containerFinalps.end() && it->second.count(nodep);
    }
    // Return the module the instances and interface ports on dotted lead to from modp, if declp
    // is an item of it, else nullptr, e.g. as a reference not retargeted yet is to an item of
    // the module an instance was specialized from
    const AstNodeModule* pathModp(const AstNodeModule* modp, const string& dotted,
                                  const AstNode* declp) {
        for (const string& name : VString::split(dotted, '.')) {
            const AstNode* const itemp = findItem(modp, name);
            if (const AstCell* const cellp = VN_CAST(itemp, Cell)) {
                modp = cellp->modp();
            } else if (const AstVar* const varp = VN_CAST(itemp, Var)) {
                // An interface port
                const AstIfaceRefDType* const irefp = VN_CAST(varp->subDTypep(), IfaceRefDType);
                modp = irefp ? irefp->ifaceViaCellp() : nullptr;
            } else {
                modp = nullptr;
            }
            if (!modp) return nullptr;
        }
        return findItem(modp, declp->name()) == declp ? modp : nullptr;
    }
    // Return whether refp, in modp, refers through an interface port of containerp connected to
    // an instance of ifacep with its defaults, or through such an instance in modp, visited
    // already, so referring to items final for it. A port of another module, e.g. of an instance
    // not specialized yet, may still have the interface it was declared with.
    bool defaultIfacePort(const AstVarXRef* refp, const AstNodeModule* modp,
                          const AstNodeModule* containerp, const AstNodeModule* ifacep) {
        if (!ifacep->user2()) return false;
        const AstNode* const itemp = findItem(modp, refp->dotted());
        if (const AstCell* const cellp = VN_CAST(itemp, Cell)) return !cellp->paramsp();
        return VN_IS(itemp, Var) && modp == containerp;
    }
    // Return the enum of itemp, recording that of the items passed, so finding the enum of every
    // item takes linear time, adding the items passed to passedr
    AstNode* enumOf(AstNode* itemp, uint64_t& passedr) {
        std::vector<AstNode*> passed;
        AstNode* curp = itemp;
        // The first item's back is its enum
        while (!m_enumps.count(curp) && curp->backp()->nextp() == curp) {
            passed.push_back(curp);
            curp = curp->backp();
        }
        const auto it = m_enumps.find(curp);
        AstNode* const enump = it != m_enumps.end() ? it->second : curp->backp();
        passed.push_back(curp);
        passedr += passed.size();
        for (AstNode* const passedp : passed) m_enumps.emplace(passedp, enump);
        return enump;
    }
    // Evaluate the parameters deps refers to as ParamVisitor would: each after those it refers
    // to, also through types, variables and functions, so it uses their final values, and
    // without recursing through long chains
    static void evaluateParams(const ParamDeps& deps) {
        std::unordered_set<const AstNode*> started;
        std::vector<std::pair<AstNode*, bool>> stack;  // Item, whether its references are done
        for (AstNode* const rootp : deps.m_roots) stack.emplace_back(rootp, false);
        while (!stack.empty()) {
            AstNode* const nodep = stack.back().first;
            const bool referencesDone = stack.back().second;
            stack.pop_back();
            if (referencesDone) {
                AstVar* const varp = VN_CAST(nodep, Var);
                if (varp && varp->isParam()) {
                    V3Const::constifyParamsEdit(varp);
                    cleanTwoStateParamValue(varp);
                }
                continue;
            }
            if (!started.emplace(nodep).second) continue;  // Done, or circular
            stack.emplace_back(nodep, true);
            // refersToTemplate walked every root and target
            for (AstNode* const targetp : deps.m_targets.at(nodep)) {
                stack.emplace_back(targetp, false);
            }
        }
    }
    // Return the items of scope, a module or generate block, by name
    std::unordered_map<string, AstNode*>& scopeItems(const AstNode* scopep) {
        const auto pair = m_scopeItems.emplace(scopep, std::unordered_map<string, AstNode*>{});
        if (pair.second) {
            const AstGenBlock* const blockp = VN_CAST(scopep, GenBlock);
            AstNode* const itemsp
                = blockp ? blockp->itemsp() : VN_AS(scopep, NodeModule)->stmtsp();
            for (AstNode* const itemp : VNList<AstNode>{itemsp}) {
                // E.g. not a generate construct, which is replaced when visited
                if (!itemp->name().empty()) pair.first->second.emplace(itemp->name(), itemp);
            }
        }
        return pair.first->second;
    }
    // Return the item named 'name' in scope, a module or generate block
    AstNode* findItem(const AstNode* scopep, const string& name) {
        const std::unordered_map<string, AstNode*>& items = scopeItems(scopep);
        const auto it = items.find(name);
        return it == items.end() ? nullptr : it->second;
    }

    // Of defparam pins of a cell setting one parameter, keep the one of the defparam last in the
    // source text (IEEE 1800-2023 23.10.1), or of those in different files, the last here, before
    // they give the instance its parameters. If one selects generate loop iterations, keep the
    // last of each scope of their defparams instead, see checkDefparamPins. Add the others to
    // checkPinps, to remove once their values are checked to be constant.
    void
    removeSupersededDefparamPins(AstCell* cellp,
                                 const std::unordered_map<const AstPin*, FileLine*>& defparamFlps,
                                 std::vector<AstPin*>& checkPinps) {
        // By parameter, whether a pin selects, the last pin of each scope, and the last pin
        struct ParamPins final {
            bool select = false;
            std::unordered_map<int, AstPin*> lastPins;
            AstPin* lastPinp = nullptr;
        };
        std::unordered_map<const AstNode*, ParamPins> params;
        std::vector<AstPin*> pins;  // In order
        for (AstPin* const pinp : cellp->paramspList()) {
            if (pinp->paramPath().empty() || !pinp->exprp()) continue;
            ParamPins& paramPins = params[paramOf(pinp)];
            paramPins.select = paramPins.select || pinp->paramPath().find('[') != string::npos;
            paramPins.lastPins[pinp->defparamScope()] = pinp;
            // Of pins with one registered value, keep that of its defparam, for errors
            FileLine* const lastFlp
                = paramPins.lastPinp ? defparamFlps.at(paramPins.lastPinp) : nullptr;
            if (!lastFlp
                || !(lastFlp->laterInSource(*defparamFlps.at(pinp))
                     || (lastFlp == defparamFlps.at(pinp)
                         && paramPins.lastPinp->fileline() == lastFlp))) {
                paramPins.lastPinp = pinp;
            }
            pins.push_back(pinp);
            m_defparamFolded.emplace(pinp->fileline(),
                                     std::make_pair(pinp->defparamScope(), nullptr));
        }
        for (AstPin* const pinp : pins) {
            const ParamPins& paramPins = params[paramOf(pinp)];
            if (paramPins.select ? paramPins.lastPins.at(pinp->defparamScope()) == pinp
                                 : paramPins.lastPinp == pinp) {
                continue;
            }
            checkPinps.push_back(pinp);
        }
    }
    static const AstNode* paramOf(const AstPin* pinp) {
        if (pinp->modVarp()) return pinp->modVarp();
        return pinp->modPTypep();
    }
    // Record the values defparam pins of an instance give, once folded. Of the last of each
    // scope, the one that wins may depend on what is built (IEEE 1800-2023 23.10.1), and
    // simulators differ, so report those with different values, one selecting generate loop
    // iterations.
    void checkDefparamPins(const AstCell* cellp, const string& instanceName,
                           const std::unordered_set<const AstPin*>& ownValuePins) {
        // Pins setting each parameter, in order seen, and whether one selects
        std::unordered_map<const AstNode*, std::pair<bool, std::vector<AstPin*>>> params;
        std::vector<const AstNode*> paramOrder;
        for (AstPin* const pinp : cellp->paramspList()) {
            if (pinp->paramPath().empty() || !pinp->exprp()) continue;
            const bool select = pinp->paramPath().find('[') != string::npos;
            AstNode* const valuep = pinp->exprp()->cloneTree(false);
            m_deleter.pushDeletep(valuep);
            if (ownValuePins.count(pinp)) {
                if (select) m_defparamSelectPins.push_back(pinp->fileline());
                m_defparamFolded[pinp->fileline()] = {pinp->defparamScope(), valuep};
            }
            DefparamValue& value
                = m_defparamTargets[defparamPath(instanceName) + "." + pinp->name()];
            value.valuep = valuep;
            value.scopes.emplace(pinp->defparamScope());
            const auto pair
                = params.emplace(paramOf(pinp), std::make_pair(false, std::vector<AstPin*>{}));
            if (pair.second) paramOrder.push_back(paramOf(pinp));
            pair.first->second.first = pair.first->second.first || select;
            pair.first->second.second.push_back(pinp);
        }
        for (const AstNode* const paramp : paramOrder) {
            const auto& paramPins = params.at(paramp);
            if (!paramPins.first) continue;
            const std::vector<AstPin*>& pins = paramPins.second;
            for (AstPin* const pinp : pins) {
                if (pinp == pins.front()) continue;
                if (defparamValuesEqual(pins.front()->exprp(), pinp->exprp())) continue;
                m_defparamTargetsDiffering.emplace(defparamPath(instanceName) + "."
                                                   + pinp->name());
                if (m_defparamsDiffering.emplace(pinp->fileline()).second) {
                    pinp->v3warn(E_UNSUPPORTED, differingUnsupported());
                }
            }
        }
    }
    // Set the instance name of modp, recording the previous one while specializing a copy
    void setInstanceName(AstNodeModule* modp, const string& name) {
        if (!m_copyOriginals.empty())
            m_copyInstanceNames.emplace_back(modp, modp->someInstanceName());
        modp->someInstanceName(name);
    }

    // Forget the declarations at and below 'nodep', before it is deleted or moved
    void forgetScopes(const AstNode* nodep) { m_scopeCache.forget(nodep); }
    AstNodeModule* nodeDeparam(AstNode* nodep, AstNodeModule* srcModp, AstNodeModule* modp,
                               const string& someInstanceName) {
        // Return new or reused de-parameterized module
        m_modp = modp;
        // Cell: Check for parameters in the instantiation.
        // We always run this, even if no parameters, as need to look for interfaces,
        // and remove any recursive references
        UINFO(4, "De-parameterize: " << nodep);
        UINFO(9, "nodeDeparam ENTER node=<"
                     << AstNode::nodeAddr(nodep) << ">" << " type=" << nodep->typeName()
                     << " srcMod=" << (srcModp ? srcModp->prettyNameQ() : "'<null>'")
                     << " srcSomeInstanceName='"
                     << (srcModp ? srcModp->someInstanceName() : string("<null>")) << "'"
                     << " parentMod=" << (modp ? modp->prettyNameQ() : "'<null>'")
                     << " parentSomeInstanceName='"
                     << (modp ? modp->someInstanceName() : string("<null>")) << "'"
                     << " inputSomeInstanceName='" << someInstanceName << "'");
        string nodeName = nodep->name();
        if (AstIfaceRefDType* const ifaceRefp = VN_CAST(nodep, IfaceRefDType)) {
            if (nodeName.empty()) nodeName = ifaceRefp->cellName();
        }
        // A class is not an instance, so it is named after the instance referring to it. Else
        // the names along a chain of class references grow, quadratic in memory.
        const string instanceName = nodeName.empty() || VN_IS(srcModp, Class)
                                        ? someInstanceName
                                        : (someInstanceName + "." + nodeName);

        // Defparam pins of a cell giving a value of their own, not one registered
        std::unordered_set<const AstPin*> ownValuePins;
        // Defparam pin of a cell -> the defparam giving its value
        std::unordered_map<const AstPin*, FileLine*> defparamFlps;
        // Pins with values of defparams superseded by later ones, to check
        std::vector<AstPin*> checkPinps;
        // Pin of a registered value, and the value of a defparam it superseded, to check
        std::vector<std::pair<const AstPin*, AstNode*>> loserValues;
        if (AstCell* const cellp = VN_CAST(nodep, Cell)) {
            m_instanceOrigNames[instanceName] = srcModp->origName();
            // Parameters set by a defparam to this cell
            std::unordered_set<const AstNode*> defparamParams;
            for (AstPin* const pinp : cellp->paramspList()) {
                if (pinp->paramPath().empty()) continue;
                m_defparamsSeen.emplace_back(pinp->fileline());
                if (pinp->defparamSharedName()) m_defparamsSharedName.emplace(pinp->fileline());
                if (defParamNames(pinp->paramPath(), instanceName)) {
                    m_defparamsMatched.emplace(pinp->fileline());
                    const bool registered = !pinp->exprp();
                    if (registered) {  // Value from the instance of the defparam's module
                        const string valuePath = defparamPath(instanceName) + "." + pinp->name();
                        const auto it = registeredDefparam(valuePath);
                        if (it != m_defparamValues.end()) {
                            pinp->exprp(it->second.m_valuep->cloneTree(false));
                            defparamFlps.emplace(pinp, it->second.m_flp);
                            for (AstNode* const loserp : it->second.m_loserps) {
                                loserValues.emplace_back(pinp, loserp);
                            }
                        }
                    }
                    if (pinp->exprp()) {
                        defparamParams.emplace(paramOf(pinp));
                        if (!registered) {
                            ownValuePins.emplace(pinp);
                            defparamFlps.emplace(pinp, pinp->fileline());
                        }
                        continue;
                    }
                    // No value: the defparam is in a generate block not built, or, for a copy
                    // (see hierPinIfacep), in a module not visited yet that copyDefparams could
                    // not evaluate. ParamVisitor::iterateDefParams registers values before
                    // specializing any instance they may set, so do not resolve copies through
                    // those.
                    if (!m_copyOriginals.empty()) m_copyStopped = true;
                }
                VL_DO_DANGLING(m_deleter.pushDeletep(pinp->unlinkFrBack()), pinp);
            }
            // IEEE 1800-2023 23.10: A defparam overrides the parameter value assignment
            for (AstPin* const pinp : cellp->paramspList()) {
                if (pinp->paramPath().empty() && defparamParams.count(paramOf(pinp))) {
                    VL_DO_DANGLING(pinp->unlinkFrBack()->deleteTree(), pinp);
                }
            }
            // Nested generic-iface forwarding (#7454): rewrite VarRef placeholders
            // left by V3LinkDot to concrete IfaceRefDTypes now that the enclosing
            // module has been specialized.
            resolveGenericIfaceForwardingPins(cellp->paramsp());
        }
        // Create new module name with _'s between the constants
        UINFOTREE(10, nodep, "", "cell");
        // Superseded values to check, resolved below as the others
        if (AstCell* const cellp = VN_CAST(nodep, Cell)) {
            for (const auto& loser : loserValues) {
                AstPin* const checkPinp
                    = new AstPin{loser.second->fileline(), -1, loser.first->name(),
                                 loser.second->cloneTree(false)};
                checkPinp->param(true);
                checkPinp->modVarp(loser.first->modVarp());
                checkPinp->modPTypep(loser.first->modPTypep());
                cellp->addParamsp(checkPinp);
                checkPinps.push_back(checkPinp);
            }
        }
        // Type queries in an instance's parameter values of members of interface instances of
        // its module read their specializations
        if (const AstCell* const cellp = VN_CAST(nodep, Cell)) {
            for (AstPin* const pinp : cellp->paramspList()) {
                if (pinp->exprp()) linkIfaceTypeQueries(pinp->exprp(), modp, m_ifaceSpecializer);
            }
        }
        // Resolve `class::member` Dots in pin values, and in any deferred
        // lparam reachable from the pin tree, so constify sees Consts.
        resolveDeferredDotsReachableFrom(nodep, modp);
        if (AstCell* const cellp = VN_CAST(nodep, Cell)) {
            removeSupersededDefparamPins(cellp, defparamFlps, checkPinps);
        }
        const std::vector<const AstPin*> typedPinps = typedPinValues(nodeParamsp(nodep));
        // Evaluate all module constants
        V3Const::constifyParamsEdit(nodep);
        for (AstPin* const pinp : checkPinps) {
            VL_DO_DANGLING(m_deleter.pushDeletep(pinp->unlinkFrBack()), pinp);
        }
        if (AstCell* const cellp = VN_CAST(nodep, Cell)) {
            checkDefparamPins(cellp, instanceName, ownValuePins);
        }
        // Set name for warnings for when we param propagate the module
        // For AstIfaceRefDType, name() returns the modport name (often empty),
        // so use cellName() which is the actual cell instance name.
        // If both are empty (interface port, not a cell), skip appending
        // to avoid double-dots in the path.
        const string prevSrcInstanceName = srcModp->someInstanceName();
        setInstanceName(srcModp, instanceName);
        UINFO(9, "nodeDeparam SET-SRC-INST srcMod="
                     << srcModp->prettyNameQ() << " someInstanceName='"
                     << srcModp->someInstanceName() << "'" << " node=<" << AstNode::nodeAddr(nodep)
                     << ">" << " nodeType=" << nodep->typeName());

        AstNodeModule* newModp = nullptr;
        if (AstCell* const cellp = VN_CAST(nodep, Cell)) {
            newModp = cellDeparam(cellp, srcModp);
        } else if (AstIfaceRefDType* const ifaceRefDTypep = VN_CAST(nodep, IfaceRefDType)) {
            newModp = ifaceRefDeparam(ifaceRefDTypep, srcModp);
        } else if (AstClassRefDType* const classRefp = VN_CAST(nodep, ClassRefDType)) {
            newModp = classRefDeparam(classRefp, srcModp);
        } else if (AstClassOrPackageRef* const classRefp = VN_CAST(nodep, ClassOrPackageRef)) {
            newModp = classRefDeparam(classRefp, srcModp);
        } else {
            nodep->v3fatalSrc("Expected module parameterization");
        }
        // Values not taken, as the instance named no specialization
        for (const AstPin* const pinp : typedPinps) {
            const auto it = m_typedPinValues.find(pinp);
            if (it != m_typedPinValues.end()) {
                VL_DO_DANGLING(it->second->deleteTree(), it->second);
                m_typedPinValues.erase(it);
            }
            const auto normedIt = m_pinNormedValues.find(pinp);
            if (normedIt != m_pinNormedValues.end()) {
                VL_DO_DANGLING(normedIt->second->deleteTree(), normedIt->second);
                m_pinNormedValues.erase(normedIt);
            }
        }
        // A specialized cell does not instantiate srcModp, so srcModp keeps its prior name
        if (newModp != srcModp) srcModp->someInstanceName(prevSrcInstanceName);
        // 'newModp' might be nullptr on error
        if (!newModp) return nullptr;

        // Set name for later warnings. A copy instances share for their defparam values keeps
        // the path of its first instance, which the others' paths stand for.
        if (VN_IS(nodep, Cell) && newModp != srcModp && m_copyOriginals.empty()
            && nestedDefparamp(srcModp)) {
            const auto pair = m_defparamCopyPaths.emplace(newModp, defparamPath(instanceName));
            if (pair.second) {
                setInstanceName(newModp, instanceName);
            } else if (pair.first->second != defparamPath(instanceName)) {
                m_sharedInstancePaths.emplace(defparamPath(instanceName), pair.first->second);
            }
        } else {
            setInstanceName(newModp, instanceName);
        }
        // In the cells' turn, so final, unlike an interface instance specialized while visiting
        // the body of its module, which its interface port actuals may specialize again. Also
        // nested interface cells specialized then, which are not specialized again.
        AstCell* const cellp = VN_CAST(nodep, Cell);
        if (m_visitCells && cellp && !m_copyOriginals.count(cellp)) {
            m_specializedCells.emplace(cellp, newModp);
        }

        UINFO(9, "nodeDeparam EXIT  node=<"
                     << AstNode::nodeAddr(nodep) << ">" << " type=" << nodep->typeName()
                     << " srcMod=" << (srcModp ? srcModp->prettyNameQ() : "'<null>'")
                     << " srcSomeInstanceName='"
                     << (srcModp ? srcModp->someInstanceName() : string("<null>")) << "'"
                     << " newMod=" << (newModp ? newModp->prettyNameQ() : "'<null>'")
                     << " newSomeInstanceName='"
                     << (newModp ? newModp->someInstanceName() : string("<null>")) << "'");

        UINFO(8, "     Done with orig " << nodep);
        // if (debug() >= 10)
        // v3Global.rootp()->dumpTreeFile(v3Global.debugFilename("param-out.tree"));
        return newModp;
    }

    // Return, and forget, the classes specialized since the previous call
    std::vector<AstClass*> takeSpecializedClassps() {
        std::vector<AstClass*> taken;
        taken.swap(m_specializedClassps);
        return taken;
    }

    VMemberMap& memberMap() { return m_memberMap; }

    // Clone every root, keeping its specialization as the live root.
    // The default clone of 'srcModp', or nullptr if none was made
    AstNodeModule* findDefaultClone(const AstNodeModule* srcModp) const {
        const auto it = m_modNameMap.find(modKey(srcModp, srcModp->name()));
        return it == m_modNameMap.end() ? nullptr : it->second.m_modp;
    }
    // The default clone of interface 'ifacep', made if needed
    AstIface* ifaceDefaultClone(AstIface* ifacep) { return VN_AS(defaultClone(ifacep), Iface); }
    void cloneRoots(AstNetlist* netlistp) {
        std::vector<AstNodeModule*> rootps;
        for (AstNodeModule* const modp : netlistp->modulespList()) {
            if (VN_IS(modp, Module) && !modp->dead() && modp->isTop()) rootps.push_back(modp);
        }
        for (AstNodeModule* const srcModp : rootps) {
            AstNodeModule* const newModp = defaultClone(srcModp);
            // Not a top, so elaboration starts at the specialization only
            srcModp->level(newModp->level() + 1);
        }
    }

    // A live reference to a type of a template, as made by widthing a type query read in the
    // template before the instance was specialized, refers to the same type of the template's
    // default clone instead, if that is the template's only specialization, so the reference is
    // the default instance's, as the template elaborated in place was before always-clone. Any
    // other is left to checkTemplateIsolation.
    void retargetToDefaultClones(AstNetlist* netlistp) {
        if (m_defaultCloneTypes.empty()) return;
        // m_defaultCloneTypes is keyed by address, and a node in a template or a default clone
        // may have been deleted since, its address reused. So an entry is followed only if its
        // key is now in a template (user1p) and its value is now a type of that template's
        // default clone (cloneTypes), of the same node type and name: any node it can be then
        // is a declaration of that template and the same declaration of its default instance.
        const VNUser1InUse user1InUse;  // AstNode::user1p -> AstNodeModule*, template it is in
        std::unordered_map<const AstNode*, const AstNodeModule*> cloneTypes;
        std::vector<AstNodeModule*> liveps;
        for (AstNodeModule* const modp : netlistp->modulespList()) {
            if (modp->parameterizedTemplate()) {
                modp->foreach([modp](AstNode* np) { np->user1p(modp); });
            } else if (!modp->dead()) {
                liveps.push_back(modp);
            }
        }
        // Only for a template whose one specialization is its default clone: else a reference
        // may be another specialization's, left to checkTemplateIsolation
        std::unordered_map<const AstNodeModule*, int> clones;
        for (const auto& pair : m_cloneSources) ++clones[pair.second];
        for (AstNodeModule* const modp : netlistp->modulespList()) {
            if (!modp->parameterizedTemplate()) continue;
            if (clones[modp] != 1) continue;
            if (AstNodeModule* const clonep = findDefaultClone(modp)) {
                clonep->foreach([&](const AstNode* np) {
                    if (VN_IS(np, NodeDType) || VN_IS(np, Typedef)) cloneTypes.emplace(np, modp);
                });
            }
        }
        const auto mapped = [&](AstNode* targetp) -> AstNode* {
            if (!targetp || !targetp->user1p()) return nullptr;
            const auto it = m_defaultCloneTypes.find(targetp);
            if (it == m_defaultCloneTypes.end()) return nullptr;
            AstNode* const newp = it->second;
            const auto cloneIt = cloneTypes.find(newp);
            if (cloneIt == cloneTypes.end() || cloneIt->second != targetp->user1p()) {
                return nullptr;
            }
            if (newp->type() != targetp->type() || newp->name() != targetp->name()) return nullptr;
            return newp;
        };
        const auto retarget = [&](AstNode* nodep) {
            if (AstNode* const newp = mapped(nodep->dtypep())) {
                nodep->dtypep(VN_AS(newp, NodeDType));
            }
            nodep->foreachLink([&](AstNode** linkpp, const char*) {
                if (AstNode* const newp = mapped(*linkpp)) *linkpp = newp;
            });
        };
        for (AstNodeModule* const modp : liveps) modp->foreach(retarget);
        netlistp->typeTablep()->foreach(retarget);
    }

    // Retire every source module, including unused ones; only clones stay live.
    void retireSourceModules(AstNetlist* netlistp) {
        // On an error an instance may keep the module it is specialized from, which stays live
        // until the imminent abort, see nodeDeparam
        std::unordered_set<const AstNodeModule*> keptps;
        if (V3Error::errorCount()) {
            netlistp->foreach([&](const AstCell* cellp) { keptps.emplace(cellp->modp()); });
        }
        for (AstNodeModule* const modp : netlistp->modulespList()) {
            if (modp->parameterizedTemplate() && !keptps.count(modp)) modp->dead(true);
        }
    }
    // CONSTRUCTORS
    explicit ParamProcessor(AstNetlist* nodep)
        : m_hierBlocks{v3Global.opt.hierBlocks(), nodep}
        , m_netlistp{nodep} {
        for (AstNodeModule* const modp : nodep->modulespList()) {
            m_allModuleNames.insert(modp->name());
            // Every source module is a template; elaboration uses its clones.
            if (elaboratesOnClones(modp)) modp->parameterizedTemplate(true);
        }
        nodep->foreach([this](const AstNodeModule* modp) {
            if (modp->hasGParam()) keepWrittenParams(modp);
        });
        nodep->foreach([this](const AstParamTypeDType* paramTypep) {
            if (defaultNamesModuleDecl(paramTypep,
                                       VN_CAST(paramTypep->aboveLoopp(), NodeModule))) {
                m_defaultsNamingModuleDecls.emplace(paramTypep);
            }
        });
        nodep->foreach([this](const AstIfaceRefDType* dtypep) {
            if (dtypep->isVirtual() && dtypep->ifacep()) {
                m_virtIfaceNames.insert(dtypep->ifacep()->origName());
            }
        });
        markStdMailboxInternals();
    }
    ~ParamProcessor() {
        V3Stats::addStat("Param, Clone insertion steps", m_statInsertSteps);
        V3Stats::addStat("Param, Interface retarget walks", m_statRetargetWalks);
        V3Stats::addStat("Param, Specializations cloned", m_statSpecializations);
        V3Stats::addStatSum("Param, Statements scanned for references", m_statStmtScans);
    }
    VL_UNCOPYABLE(ParamProcessor);
};

//######################################################################
// Record classes that are referenced with parameter pins

class ClassRefUnlinkerVisitor final : public VNVisitor {

public:
    explicit ClassRefUnlinkerVisitor(AstNetlist* netlistp) { iterate(netlistp); }
    void visit(AstClassOrPackageRef* nodep) override {
        if (nodep->paramsp()) {
            if (AstClass* const classp = VN_CAST(nodep->classOrPackageSkipp(), Class)) {
                if (classp->hasGParam()) {  // Template, removed below
                    // Check if this ClassOrPackageRef is the lhsp of a DOT node
                    AstDot* const dotp = VN_CAST(nodep->backp(), Dot);
                    if (dotp && dotp->lhsp() == nodep) {
                        // Replace DOT with just its rhsp to avoid leaving DOT with null lhsp
                        dotp->replaceWith(dotp->rhsp()->unlinkFrBack());
                        VL_DO_DANGLING2(pushDeletep(dotp), dotp, nodep);
                    } else if (dotp) {
                        // Keep the rhsp of a DOT, as a DOT needs one, and drop its parameters.
                        // Specializing removes them, so only a reference left unspecialized,
                        // in the template of a parameterized module or after an error, has any.
                        pushDeletep(nodep->paramsp()->unlinkFrBackWithNext());
                    } else {
                        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                    }
                }
            }
        }
    }
    void visit(AstClass* nodep) override {}  // don't iterate inside classes
    void visit(AstNode* nodep) override { iterateChildren(nodep); }
};

//######################################################################
//  Relink RefDType nodes to point to parameterized classes' type parameters

class ParamClassRefDTypeRelinkVisitor final : public VNVisitor {

    ParamProcessor& m_processor;  // Finds members through bases, knows inherited links
    std::vector<AstClass*> m_classps;  // Current class and the classes enclosing it

    // Owner-tracking state for the post-clone REFDTYPE typedef retargeting
    // (see retargetRefDType()). m_ownerModp is the most recently entered
    // AstNodeModule (or AstClass). m_origNameToClone / m_ambiguous are
    // rebuilt lazily on the first AstRefDType visit per owner; the
    // m_ownerMapForp cache key avoids rebuilding when the owner is unchanged
    // (e.g. across siblings under the same parent).
    AstNodeModule* m_ownerModp = nullptr;
    AstNodeModule* m_ownerMapForp = nullptr;  // Owner for which m_origNameToClone was last built
    std::unordered_map<std::string, AstClass*> m_origNameToClone;
    std::unordered_set<std::string> m_ambiguous;  // Original names that map to more than one clone

    // Key of a class's template, as a specialization shares the origName and scope of the
    // template, while same-named classes of different packages differ in scope
    static string classKey(const AstClass* classp) {
        return classp->dtypeNameScope()
               + (classp->origName().empty() ? classp->name() : classp->origName());
    }

    void ensureOwnerMap() {
        if (m_ownerMapForp == m_ownerModp) return;
        m_ownerMapForp = m_ownerModp;
        m_origNameToClone.clear();
        m_ambiguous.clear();
        if (!m_ownerModp) return;
        // Skip bare/generic class templates: their bodies are not
        // authoritative for any specialization, and their self-typedefs
        // (e.g. `typedef cls#(P,Q) this_type;` inside a parameterized class)
        // would otherwise be treated as ground truth and cause REFDTYPEs in
        // the body to be retargeted at the bare template.
        if (AstClass* const ownerClassp = VN_CAST(m_ownerModp, Class)) {
            if (ownerClassp->hasGParam()) return;
        }
        for (AstNode* const sp : m_ownerModp->stmtspList()) {
            AstTypedef* const tdp = VN_CAST(sp, Typedef);
            if (!tdp) continue;
            AstClassRefDType* const crdtp = VN_CAST(tdp->subDTypep(), ClassRefDType);
            if (!crdtp || !crdtp->classp()) continue;
            AstClass* const targetp = crdtp->classp();
            // A typedef pointing at a still-generic template is a forward
            // declaration / unresolved reference, not ground truth.
            if (targetp->hasGParam()) continue;
            const std::string origName = classKey(targetp);
            const auto pair = m_origNameToClone.emplace(origName, targetp);
            // Two locally-resolved typedefs pointing at different
            // specializations of the same template -> ambiguous; we cannot
            // safely guess which one a stripped REFDTYPE meant.
            if (!pair.second && pair.first->second != targetp) m_ambiguous.insert(origName);
        }
    }

    // The innermost class being visited that is a specialization of the same class, or nullptr
    AstClass* enclosingClassp(const AstClass* classp) const {
        const AstNodeModule* const templatep = m_processor.templatep(classp);
        for (auto it = m_classps.rbegin(); it != m_classps.rend(); ++it) {
            if (m_processor.templatep(*it) == templatep) return *it;
        }
        return nullptr;
    }

    // Re-resolve REFDTYPE.typedefp/refDTypep using the containing module's
    // own resolved typedef chain. The eager retargeting in deepCloneModule
    // blindly retargets every captured entry to whichever sibling clone is
    // being created, so when a referenced parameterized class is cloned more
    // than once (e.g. driver -> driver__I5 + driver__I6), the second sibling
    // stomps the bindings made by the first. By this point each owner's
    // typedefs have been correctly bound (via classRefDeparam), so we use
    // those local typedefs as ground truth.
    void retargetRefDType(AstRefDType* refp) {
        if (!m_ownerModp) return;
        // An inherited member is not named through an owner's typedef
        if (m_processor.isInheritedTypeRef(refp)) return;
        // Qualified with a parameter list, even '#()', or through a typedef, it names the
        // specialization its qualifier was resolved to (IEEE 1800-2023 8.25.1)
        const AstClassOrPackageRef* const classRefp
            = VN_CAST(refp->classOrPackageOpp(), ClassOrPackageRef);
        if (classRefp
            && (classRefp->paramList() || VN_IS(classRefp->classOrPackageNodep(), Typedef))) {
            return;
        }

        // IEEE 1800-2023 8.25.1: a bare class-qualified reference to the class
        // being compiled means the current specialization, but V3LinkDot binds
        // it to the default instance, so a typedef reached through it widens
        // with the template's defaults (#8348). Rebind it to the
        // specialization's own typedef.
        if (VN_IS(m_ownerModp, Class)) {
            if (!refp->paramsp()) {
                // What the reference resolves to: the class it is qualified
                // by, as an inherited typedef's owner is a base, else its
                // typedef's owner if linked.
                const AstClass* refClassp = nullptr;
                if (classRefp) {
                    refClassp = VN_CAST(classRefp->classOrPackageSkipp(), Class);
                } else if (AstTypedef* const tdp = refp->typedefp()) {
                    refClassp = VN_CAST(V3LinkDotIfaceCapture::findOwnerModule(tdp), Class);
                }
                // A specialization of the same class as the class or an enclosing one => bare
                // self reference, also from a nested class
                AstClass* const ownerClassp = refClassp ? enclosingClassp(refClassp) : nullptr;
                if (ownerClassp && !ownerClassp->hasGParam() && refClassp != ownerClassp) {
                    AstClass* memberClassp = nullptr;
                    AstTypedef* const selfTdp
                        = VN_CAST(m_processor.findClassMember(ownerClassp, refp->name(),
                                                              memberClassp /*ref*/),
                                  Typedef);
                    if (selfTdp) {
                        UINFO(9, "post-param REFDTYPE self-reference retarget: "
                                     << refp << " from " << refClassp->name() << " to "
                                     << ownerClassp->name());
                        refp->typedefp(selfTdp);
                        refp->classOrPackagep(memberClassp);
                        refp->refDTypep(selfTdp->subDTypep());
                        return;
                    }
                }
            }
        }

        AstTypedef* const oldTdp = refp->typedefp();
        if (!oldTdp) return;
        AstClass* const oldOwnerp = VN_CAST(V3LinkDotIfaceCapture::findOwnerModule(oldTdp), Class);
        if (!oldOwnerp) return;

        ensureOwnerMap();
        if (m_origNameToClone.empty()) return;
        const std::string origName = classKey(oldOwnerp);
        if (m_ambiguous.count(origName)) {
            // The owner has two locally-resolved typedefs pointing at
            // different specializations of the same template, e.g.:
            //   typedef driver #(.IW(5)) drv5_t;
            //   typedef driver #(.IW(6)) drv6_t;
            // A stripped REFDTYPE only carries the origName, so we cannot
            // tell which sibling it meant; leave it alone.
            UINFO(9, "post-param REFDTYPE retarget skipped (ambiguous owner '" << origName
                                                                               << "'): " << refp);
            return;
        }
        const auto it = m_origNameToClone.find(origName);
        if (it == m_origNameToClone.end()) return;
        AstClass* const correctClassp = it->second;
        if (correctClassp == oldOwnerp) return;
        // Another class of the same name
        if (m_processor.templatep(correctClassp) != m_processor.templatep(oldOwnerp)) return;
        AstTypedef* const newTdp
            = V3LinkDotIfaceCapture::findTypedefInModule(correctClassp, refp->name());
        if (!newTdp) {
            // The owner map says correctClassp is the right specialization,
            // but it does not declare a typedef named refp->name(). Caveats
            // of findTypedefInModule (e.g. typedef declared in a base class,
            // not the specialization we resolved to) can land us here.
            UINFO(9, "post-param REFDTYPE retarget skipped (no typedef '"
                         << refp->name() << "' in " << correctClassp->name() << "): " << refp);
            return;
        }
        // typedefp / classOrPackagep / refDTypep must agree. If newTdp lacks
        // a subDTypep we cannot keep all three in sync, so skip the entire
        // retarget rather than leaving the REFDTYPE half-updated.
        if (!newTdp->subDTypep()) {
            UINFO(9, "post-param REFDTYPE retarget skipped (newTdp has null subDTypep): " << refp);
            return;
        }
        refp->typedefp(newTdp);
        refp->classOrPackagep(correctClassp);
        refp->refDTypep(newTdp->subDTypep());
        UINFO(9, "post-param REFDTYPE re-resolve: " << refp << " from " << oldOwnerp->name()
                                                    << " to " << correctClassp->name());
    }

public:
    ParamClassRefDTypeRelinkVisitor(AstNetlist* netlistp, ParamProcessor& processor)
        : m_processor{processor} {
        iterate(netlistp);
    }
    void visit(AstNodeModule* nodep) override {
        VL_RESTORER(m_ownerModp);
        m_ownerModp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstClass* nodep) override {
        VL_RESTORER(m_ownerModp);
        m_ownerModp = nodep;
        m_classps.push_back(nodep);
        iterateChildren(nodep);
        m_classps.pop_back();
    }
    void visit(AstRefDType* nodep) override {
        iterateChildren(nodep);
        // Redirect a reference to a class template's type parameter to its default clone
        if (AstParamTypeDType* const paramtypep = VN_CAST(nodep->refDTypep(), ParamTypeDType)) {
            if (AstParamTypeDType* const newp
                = defaultCloneMember(m_processor.memberMap(), paramtypep)) {
                nodep->refDTypep(newp);
                nodep->classOrPackagep(VN_AS(newp->aboveLoopp(), Class));
            }
        }
        // Retarget REFDTYPE.typedefp using the current owner's own
        // resolved typedefs as ground truth (handles sibling-clone stomping).
        retargetRefDType(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }
};

//######################################################################
// Process parameter top state

class ParamState final {
public:
    // STATE - across all visitors
    std::vector<AstClass*> m_paramClasses;  // Parameterized classes
    std::vector<AstDot*> m_dots;  // Dot references to process
    // Work queue keyed by (!isIface, level) so interfaces are always processed
    // before non-interfaces.  This ensures interface clones have their types
    // properly widthed before any module that references those types.
    using WQKey = std::pair<bool, int>;
    std::multimap<WQKey, AstNodeModule*> m_workQueueNext;  // Modules left to process
    // Map from module to the modules that instantiate it, in the order found (may repeat).
    // Ordered, not a pointer set, so where fixLevel() breaks a cycle of parameterized classes
    // does not depend on memory layout.
    std::unordered_map<AstNodeModule*, std::vector<AstNodeModule*>> m_parentps;
};

//######################################################################
// Process parameter visitor

class ParamVisitor final : public VNVisitor {
    // NODE STATE
    // AstNodeModule::user1 -> bool: already fixed level (temporary)
    // AstNodeDType::user2  -> bool: already visited from typedef

    // STATE - across all visitors
    ParamState& m_state;  // Common state
    ParamProcessor m_processor;  // De-parameterize a cell, build modules
    // Interfaces whose nested interface cells are specialized (see specializeNestedIfaceCells)
    std::unordered_set<const AstNodeModule*> m_nestedSpecializedModps;
    VDouble0 m_statStmtScans;  // Statements scanned for references
    GenForUnroller m_unroller;  // Unroller for AstGenFor

    bool m_iterateModule = false;  // Iterating module body
    string m_unlinkedTxt;  // Text for AstUnlinkedRef
    // Cells left to process (in current module), keyed by (!isIface, !inClassExtends)
    std::multimap<std::pair<bool, bool>, AstNode*> m_cellps;
    std::unordered_map<const AstNode*, std::string>
        m_genHierNames;  // Maps ast nodes to generated hierarchy names
    std::map<const AstRefDType*, bool>
        m_isCircular;  // Stores information whether `AstRefDType` is circular
    using VarsByName = std::unordered_map<std::string, AstVar*>;
    // Persists across modules; one specialized interface clone serves every module bound to it
    std::unordered_map<const AstNodeModule*, VarsByName> m_ifaceParams;
    // Class or package scoping each class reference 'Scope::Name' in the body of the module
    // being processed, until relinkScopedClassRef relinks it, or nullptr once it rejected it.
    // Like m_cellps entries, the references outlive the drain (see iterateGenerateCond).
    std::unordered_map<const AstClassOrPackageRef*, AstClassOrPackageRef*> m_scopeRefps;
    // The names in a scope that a hierarchical name can continue through (IEEE 1800-2023 23.8)
    struct ScopeNames final {
        std::unordered_set<std::string> m_cells;  // Instances
        // Named blocks, including those of generate constructs and processes, to the names
        // declared directly in them
        std::unordered_map<std::string, std::unordered_set<std::string>> m_blockItems;
    };
    // Plain instances and variables among a module's statements, and whether it has an
    // interface port; gathered for type queries through instances (see moduleItems)
    struct ModuleItems final {
        std::unordered_map<std::string, AstCell*> m_cells;  // Plain instances, by name
        VarsByName m_vars;  // Variables, by name
        bool m_ifacePorts = false;  // Has an interface port
        ScopeNames m_scopeNames;  // Names in its own scope
        std::unordered_set<const AstNode*> m_typeDecls;  // Its typedefs and type parameters
        bool m_typeDeclsFound = false;  // m_typeDecls is gathered
    };
    std::unordered_map<const AstNodeModule*, ModuleItems> m_moduleItems;
    // A generate block being iterated, with its plain instances once a type query needs them
    struct GenScope final {
        const AstGenBlock* m_blockp;  // The block
        string m_hierName;  // Its generate portion of the hierarchy name
        std::unordered_map<std::string, AstCell*> m_cells;  // Its plain instances, by name
        ScopeNames m_scopeNames;  // Names in its own scope
        bool m_cellsFound = false;  // m_cells and m_scopeNames are gathered
    };
    std::vector<GenScope> m_genScopes;  // Enclosing generate blocks, innermost last
    // Number of m_genScopes, outermost first, a name is looked up in, see
    // specializeDeclTypeQueryRefs
    size_t m_genScopesVisible = std::numeric_limits<size_t>::max();
    bool m_inDeclTypeQuery = false;  // In specializeDeclTypeQueryRefs
    bool m_typeQueryQuiet = false;  // A type query not handled is left as before, unreported
public:
    // A declaration a type query read in the module an instance is specialized from, of a type
    // the specialization cannot change (see ParamTop::retargetTemplateTypedefRefs)
    struct ReadInPlace final {
        const AstCell* m_cellp;  // The instance read through
        const AstNodeModule* m_modp;  // The module read, it is specialized from
        const AstVar* m_varp;  // The declaration read
    };

private:
    std::vector<ReadInPlace> m_readsInPlace;  // The declarations read so

    // STATE - for current visit position (use VL_RESTORER)
    AstNodeModule* m_modp = nullptr;  // Module iterating
    // References with an index reading through a generate block, see visit(AstUnlinkedRef),
    // and the innermost named generate block containing each
    std::vector<std::pair<AstUnlinkedRef*, const AstGenBlock*>> m_genIndexRefps;
    // Innermost named generate block containing each named one in the module
    std::unordered_map<const AstGenBlock*, const AstGenBlock*> m_genBlockParents;
    bool m_genBuilt = false;  // The generate blocks of the module are built
    std::unordered_set<std::string> m_ifacePortNames;  // Interface port names in current module
    std::unordered_map<std::string, AstCell*>
        m_ifaceInstCells;  // Local interface instance cells in current module, keyed by name
    VarsByName m_modIfaceRefs;  // Interface-ref Vars in current module, keyed by name
    bool m_modIfaceRefsDone = false;  // m_modIfaceRefs has been gathered for m_modp
    string m_generateHierName;  // Generate portion of hierarchy name
    const AstGenBlock* m_genBlockp = nullptr;  // Generate block being visited
    bool m_inGenerateCond = false;  // Traversing a generate condition; see iterateGenerateCond
    bool m_inCellParams = false;  // Specializing for the parameter values of an instance
    VDouble0 m_statGenCondRefs;  // Statistic tracking
    bool m_inClassExtends = false;  // Traversing the base of a class

    // METHODS

    // Register the defparams of a scope, before an instance they set is specialized, possibly
    // early as an interface (see visit(AstDefParam))
    void iterateDefParams(AstNode* stmtsp) {
        for (AstNode* const nodep : VNList<AstNode>{stmtsp}) {
            if (AstDefParam* const defParamp = VN_CAST(nodep, DefParam)) {
                iterate(defParamp);
            } else if (const AstGenBlock* const blockp = VN_CAST(nodep, GenBlock)) {
                // Unnamed, so in this scope (see LinkDotFindVisitor::visit(AstGenBlock))
                if (blockp->name().empty()) iterateDefParams(blockp->itemsp());
            }
        }
    }

    // V3LinkDot links a class scoped by a class, 'Outer#(..)::Name', to the member of the
    // scope's template, or not at all through a type parameter. Before nodep is specialized,
    // relink it, and first the rest of its chain, 'Outer#(..)::Mid::Name', to the member of the
    // scope's specialization. Return false if nodep is not a member of its scope, after
    // reporting it, or if an earlier link of its chain is not: nodep must not be specialized.
    bool relinkScopedClassRef(AstClassOrPackageRef* nodep, AstNodeModule* modp) {
        const auto it = m_scopeRefps.find(nodep);
        if (it == m_scopeRefps.end()) return true;  // Not scoped, or already relinked
        AstClassOrPackageRef* const scopeRefp = it->second;
        if (!scopeRefp) return false;  // Already rejected
        // Relink each reference once: a scope relinked here may since have been specialized
        m_scopeRefps.erase(it);
        if (!relinkScopedClassRef(scopeRefp, modp)) return rejectScopedClassRef(nodep);
        if (!scopeRefp->classOrPackageNodep()) {
            // V3LinkDot resolves the scope, an inherited type parameter, after V3Param
            if (!nodep->paramsp()) return true;
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Parameterized class reference through a scope resolved "
                          "after parameterization, such as an inherited type parameter: "
                              << nodep->prettyNameQ() << ".");
            return rejectScopedClassRef(nodep);
        }
        // A typedef scope, 'Outer#(..)::alias_t::Name', may be specialized only later, from its
        // declaration, so specialize it now, once, in the context of its declaration
        AstClassRefDType* const scopeDTypep
            = classRefDTypeOfNode(scopeRefp->classOrPackageNodep());
        if (scopeDTypep && (scopeDTypep->paramsp() || scopeDTypep->classp()->hasGParam())) {
            AstNodeModule* const ownerModp = V3LinkDotIfaceCapture::findOwnerModule(scopeDTypep);
            UASSERT_OBJ(ownerModp, scopeDTypep, "Class type outside of any module");
            m_processor.nodeDeparam(scopeDTypep, scopeDTypep->classp(), ownerModp,
                                    ownerModp->someInstanceName());
        }
        AstNodeModule* const scopeModp = scopeRefp->classOrPackageSkipp();
        if (!scopeModp) {
            scopeRefp->v3error("Class scope resolution of "
                               << nodep->prettyNameQ() << " is through "
                               << scopeRefp->prettyNameQ()
                               << ", which is not a class (IEEE 1800-2023 8.23).");
            return rejectScopedClassRef(nodep);
        }
        AstClass* const scopeClassp = VN_CAST(scopeModp, Class);
        if (!scopeClassp) return true;  // A package, so not specialized
        // The member, declared in the scope or the nearest class it extends
        AstClass* memberClassp = nullptr;
        AstNode* const memberp = m_processor.findClassMember(
            scopeClassp, nodep->name(), memberClassp /*ref*/, true /*anyMember*/);
        if (VN_IS(memberp, ParamTypeDType) && nodep->paramsp()) {
            return rejectTypeParamParams(nodep);
        }
        if (!isScopedClassMember(nodep, memberp)) {
            // One the chain does not specialize through is left to V3LinkDot, which reports it
            if (!nodep->paramsp() && !scopesParamedRef(nodep)) return true;
            nodep->v3error("Package/class for ':: reference' not found: " << nodep->prettyNameQ());
            return rejectScopedClassRef(nodep);
        }
        // V3LinkDot did not link the parameters of a reference it left unlinked
        if (!nodep->classOrPackageNodep() && !isResolvableParams(nodep, modp)) {
            return rejectScopedClassRef(nodep);
        }
        // The pins link to the formals of the template's member, if any. Link them by name to
        // those of memberp, or by position as V3LinkDot names a positional pin.
        std::vector<std::pair<AstPin*, AstNode*>> formals;
        std::unordered_map<const AstNode*, AstPin*> formalPins;  // Finds duplicates
        for (AstPin *pinp = nodep->paramsp(), *nextp; pinp; pinp = nextp) {
            nextp = VN_AS(pinp->nextp(), Pin);
            AstNode* const formalp = findFormal(VN_AS(memberp, Class), pinp);
            if (!formalp) {
                VL_DO_DANGLING(pushDeletep(pinp->unlinkFrBack()), pinp);
                continue;
            }
            if (!ParamProcessor::isGParamMember(formalp)) {
                const string kind = V3LinkDot::nodeTextType(formalp);
                pinp->v3error("Instance attempts to override "
                              << pinp->prettyNameQ() << " as a parameter, but it is "
                              << VString::aOrAn(kind) << ' ' << kind);
                return rejectScopedClassRef(nodep);
            }
            const auto pair = formalPins.emplace(formalp, pinp);
            if (!pair.second) {
                const AstPin* const origp = pair.first->second;
                pinp->v3error("Duplicate parameter connection: "
                              << pinp->prettyNameQ() << '\n'
                              << pinp->warnContextPrimary() << '\n'
                              << origp->warnOther()
                              << "... Location of original parameter connection\n"
                              << origp->warnContextSecondary());
                return rejectScopedClassRef(nodep);
            }
            formals.emplace_back(pinp, formalp);
        }
        nodep->classOrPackageNodep(memberp);
        for (const auto& pair : formals) {
            pair.first->modVarp(VN_CAST(pair.second, Var));
            pair.first->modPTypep(VN_CAST(pair.second, ParamTypeDType));
        }
        return true;
    }
    // Return the parameter of classp pinp sets, or the member pinp wrongly names, or nullptr
    // after reporting pinp, as V3LinkDot does, if classp has no such member
    AstNode* findFormal(AstClass* classp, const AstPin* pinp) {
        const string& name = pinp->name();
        AstNode* const directp = m_processor.classMember(classp, name);
        if (directp && ParamProcessor::isGParamMember(directp)) return directp;
        // A named pin may wrongly name a member V3LinkDot would find, maybe inherited; a
        // positional one names no member
        AstNode* foundp = directp;
        if (!foundp && pinp->svDotName()) {
            AstClass* memberClassp = nullptr;
            foundp = m_processor.findClassMember(classp, name, memberClassp /*ref*/,
                                                 true /*anyMember*/, true /*linkDotImports*/);
        }
        if (const AstEnumItemRef* const itemRefp = VN_CAST(foundp, EnumItemRef)) {
            foundp = itemRefp->itemp();
        }
        // An inherited parameter is not one of classp's, so not found
        if (foundp && !ParamProcessor::isGParamMember(foundp)) return foundp;
        // As V3LinkDot, drop the placeholder of an empty '#()' silently
        if (pinp->exprp() || pinp->svDotName()) {
            VSpellCheck speller;
            m_processor.pushParamCandidates(classp, speller);
            const string suggest = speller.bestCandidateMsg(pinp->prettyName());
            pinp->v3warn(PINNOTFOUND, "Parameter not found: "
                                          << pinp->prettyNameQ() << '\n'
                                          << (suggest.empty() ? "" : pinp->warnMore() + suggest)
                                          << '\n'
                                          << pinp->warnContextPrimary());
        }
        return nullptr;
    }
    // True if V3Param can resolve every name in the parameters of nodep, which V3LinkDot left
    // unlinked: only members of the class specialization modp. Else report nodep.
    bool isResolvableParams(const AstClassOrPackageRef* nodep, AstNodeModule* modp) {
        AstClass* const classp = VN_CAST(modp, Class);
        const bool inSpecialization = classp && !classp->hasGParam();
        AstNode* unresolvedp = nullptr;
        for (const AstPin* const pinp : nodep->paramspList()) {
            if (!pinp->exprp()) continue;
            pinp->exprp()->foreach([&](AstNode* const exprp) {
                if (!unresolvedp
                    && !isResolvableNode(exprp, inSpecialization ? classp : nullptr)) {
                    unresolvedp = exprp;
                }
            });
        }
        if (!unresolvedp) return true;
        const AstDot* const dotp = VN_CAST(unresolvedp, Dot);
        unresolvedp->v3warn(E_UNSUPPORTED,
                            "Unsupported: Parameter value naming "
                                << (dotp ? dotp->rhsp() : unresolvedp)->prettyNameQ()
                                << ", other than a member of the enclosing class not hidden by a "
                                   "local declaration, of a class reference through a type "
                                   "parameter without a class default.");
        return false;
    }
    // True if V3Param can resolve exprp, a node of a parameter value in class specialization
    // classp, or nullptr outside one: it names nothing, or a member of classp no local
    // declaration hides
    bool isResolvableNode(AstNode* exprp, AstClass* classp) {
        const AstRefDType* const refp = VN_CAST(exprp, RefDType);
        const bool isName
            = VN_IS(exprp, ParseRef)
              || (refp && !refp->typedefp() && !refp->refDTypep() && !refp->typeofp());
        if (VN_IS(exprp, Dot) || VN_IS(exprp, NodeFTaskRef)
            || (isName && refp && refp->classOrPackageOpp())) {
            return false;
        }
        if (!isName) return true;
        AstClass* memberClassp = nullptr;
        AstNode* const memberp
            = classp ? m_processor.findClassMember(classp, exprp->name(), memberClassp /*ref*/)
                     : nullptr;
        return (VN_IS(memberp, Var) || VN_IS(memberp, ParamTypeDType) || VN_IS(memberp, Typedef))
               && !isLocalName(exprp, exprp->name());
    }
    // True if memberp can be what nodep names: a class, or, without parameters, as a scope in
    // a chain, a type that is a class
    static bool isScopedClassMember(const AstClassOrPackageRef* nodep, AstNode* memberp) {
        if (VN_IS(memberp, Class)) return true;
        return memberp && !nodep->paramsp() && classRefDTypeOfNode(memberp);
    }
    // Report the parameters of nodep, a type parameter, and reject the rest of its chain
    bool rejectTypeParamParams(AstClassOrPackageRef* nodep) {
        m_processor.reportTypeParamParams(nodep);
        return rejectScopedClassRef(nodep);
    }
    // True if a declaration local to a task, block, foreach loop or 'with' enclosing nodep,
    // inside its class, is named name, so hides a class member of that name
    static bool isLocalName(AstNode* nodep, const string& name) {
        for (AstNode* upp = nodep->aboveLoopp(); upp && !VN_IS(upp, NodeModule);
             upp = upp->aboveLoopp()) {
            AstNode* declsp = nullptr;
            if (const AstNodeFTask* const ftaskp = VN_CAST(upp, NodeFTask)) {
                declsp = ftaskp->declsp();
            } else if (const AstNodeBlock* const blockp = VN_CAST(upp, NodeBlock)) {
                declsp = blockp->declsp();
            } else if (const AstForeach* const foreachp = VN_CAST(upp, Foreach)) {
                declsp = foreachp->headerp()->elementsp();
            } else if (const AstWith* const withp = VN_CAST(upp, With)) {
                if (withp->valueArgRefp()->name() == name) return true;
            }
            for (const AstNode* declp = declsp; declp; declp = declp->nextp()) {
                if (declp->name() == name || isEnumItemName(declp, name)) return true;
            }
        }
        return false;
    }
    // True if declp, a declaration, declares an enum type with an item named name
    static bool isEnumItemName(const AstNode* declp, const string& name) {
        const AstNodeDType* dtypep = nullptr;
        if (const AstTypedef* const typedefp = VN_CAST(declp, Typedef)) {
            dtypep = typedefp->childDTypep();
        } else if (const AstVar* const varp = VN_CAST(declp, Var)) {
            dtypep = varp->childDTypep();
        }
        const AstEnumDType* const enump = VN_CAST(dtypep, EnumDType);
        if (!enump) return false;
        for (const AstEnumItem* itemp = enump->itemsp(); itemp;
             itemp = VN_AS(itemp->nextp(), EnumItem)) {
            if (itemp->name() == name) return true;
        }
        return false;
    }
    // Whether a reference with parameters follows nodep in its chain, 'nodep::Name#(..)'. Only
    // for reporting a member not found, so walking up is not on a hot path.
    static bool scopesParamedRef(const AstClassOrPackageRef* nodep) {
        const AstNode* scopep = nodep;
        const AstDot* const dotp = VN_CAST(nodep->backp(), Dot);
        if (dotp && dotp->rhsp() == nodep) scopep = dotp;
        const AstDot* const upperp = VN_CAST(scopep->backp(), Dot);
        if (!upperp || upperp->lhsp() != scopep) return false;
        const AstClassOrPackageRef* const nextp = VN_CAST(upperp->rhsp(), ClassOrPackageRef);
        return nextp && (nextp->paramsp() || scopesParamedRef(nextp));
    }
    // Reject nodep, and so the rest of its chain, removing the parameters it can't use
    bool rejectScopedClassRef(AstClassOrPackageRef* nodep) {
        if (nodep->paramsp()) pushDeletep(nodep->paramsp()->unlinkFrBackWithNext());
        m_scopeRefps.emplace(nodep, nullptr);
        return false;
    }

    void processWorkQ() {
        UASSERT(!m_iterateModule, "Should not nest");
        std::multimap<ParamState::WQKey, AstNodeModule*> workQueue;
        m_generateHierName = "";
        m_iterateModule = true;

        // Visit all cells under module, recursively
        while (true) {
            // Classes specialized since the last pass still need their bodies elaborated
            for (AstClass* const classp : m_processor.takeSpecializedClassps()) {
                m_state.m_workQueueNext.emplace(ParamState::WQKey{true, classp->level()}, classp);
            }
            if (workQueue.empty()) std::swap(workQueue, m_state.m_workQueueNext);
            if (workQueue.empty()) break;

            const auto itm = workQueue.cbegin();
            AstNodeModule* const modp = itm->second;
            workQueue.erase(itm);
            m_processor.visitModp(modp);
            // Starting a new module, so what was learned about the last one no longer holds
            m_moduleItems.clear();

            // Process once; note user2 will be cleared on specialization, so we will do the
            // specialized module if needed
            if (!modp->user2SetOnce()) {
                UINFO(9, "processWorkQ module begin mod='"
                             << modp->name() << "' orig='" << modp->origName() << "'"
                             << " someInstanceName='" << modp->someInstanceName() << "'"
                             << " hasGParam=" << (modp->hasGParam() ? "yes" : "no")
                             << " dead=" << (modp->dead() ? "yes" : "no"));

                // TODO: this really should be an assert, but classes and hier_blocks are
                // special...
                if (modp->someInstanceName().empty()) modp->someInstanceName(modp->origName());

                // Iterate the body
                m_processor.visitModpBody();
                {
                    VL_RESTORER(m_modp);
                    VL_RESTORER_CLEAR(m_ifacePortNames);
                    VL_RESTORER_CLEAR(m_ifaceInstCells);
                    VL_RESTORER_CLEAR(m_modIfaceRefs);
                    VL_RESTORER(m_modIfaceRefsDone);
                    VL_RESTORER(m_genBlockp);
                    VL_RESTORER_CLEAR(m_genIndexRefps);
                    VL_RESTORER_CLEAR(m_genBlockParents);
                    VL_RESTORER(m_genBuilt);
                    m_modp = modp;
                    m_modIfaceRefsDone = false;
                    m_genBlockp = nullptr;
                    m_genBuilt = false;
                    iterateDefParams(modp->stmtsp());
                    iterateChildren(modp);
                    m_genBuilt = true;
                    for (const auto& itr : m_genIndexRefps) {
                        itr.first->cellrefp()->foreach(
                            [&](AstVarXRef* xrefp) { relinkGenIndexRef(xrefp, itr.second); });
                        iterate(itr.first);
                    }
                }
            }

            m_processor.visitModpCells();
            // Process interface cells, then non-interface cells, which may reference an interface
            // cell. Specialize the base of a class before the rest, whose parameter overrides may
            // use names it inherits.
            while (!m_cellps.empty()) {
                const auto itim = m_cellps.cbegin();
                AstNode* const cellp = itim->second;
                // Past the references under a class base, the base is specialized
                if (itim->first == std::make_pair(true, true)) m_processor.visitBaseQueued(false);
                m_cellps.erase(itim);

                // Consume the generated hierarchy name for the node
                string genHierName;
                const auto genHierIt = m_genHierNames.find(cellp);
                if (genHierIt != m_genHierNames.end()) {
                    genHierName = std::move(genHierIt->second);
                    m_genHierNames.erase(genHierIt);
                }

                AstNodeModule* srcModp = nullptr;
                if (const AstCell* modCellp = VN_CAST(cellp, Cell)) {
                    srcModp = modCellp->modp();
                } else if (AstClassOrPackageRef* const classRefp
                           = VN_CAST(cellp, ClassOrPackageRef)) {
                    if (!relinkScopedClassRef(classRefp, modp)) continue;
                    // A middle of a chain relinked to a typedef, 'C::Mid::Name' with Mid a
                    // typedef of the actual C, is specialized from its declaration, before Name
                    if (VN_IS(classRefp->classOrPackageNodep(), Typedef)) continue;
                    if (VN_IS(classRefp->classOrPackageNodep(), ParamTypeDType)) {
                        if (classRefp->paramsp()) rejectTypeParamParams(classRefp);
                        continue;
                    }
                    srcModp = classRefp->classOrPackageSkipp();
                } else if (const AstClassRefDType* classRefp = VN_CAST(cellp, ClassRefDType)) {
                    srcModp = classRefp->classp();
                } else if (const AstIfaceRefDType* ifaceRefp = VN_CAST(cellp, IfaceRefDType)) {
                    srcModp = ifaceRefp->ifacep();
                } else {
                    cellp->v3fatalSrc("Expected module parameterization");
                }
                if (!srcModp) continue;

                // Update path
                const string someInstanceName = modp->someInstanceName() + genHierName;

                // Apply parameter specialization
                if (AstNodeModule* const newModp
                    = m_processor.nodeDeparam(cellp, srcModp, modp, someInstanceName)) {

                    if (VN_IS(srcModp, Iface)) {
                        logTemplateLeakRefs(modp, srcModp, "after queued nodeDeparam", cellp);
                        // After the interface cell is rewired to its clone,
                        // retarget REFDTYPEs in the parent module that still
                        // reference the template interface's types.
                        if (V3LinkDotIfaceCapture::enabled()) {
                            if (const AstCell* const modCellp = VN_CAST(cellp, Cell)) {
                                if (newModp != srcModp) {
                                    m_processor.retargetIfaceRefs(modp, modCellp->name());
                                }
                            }
                        }
                    }

                    // Add the (now potentially specialized) child module to the work queue
                    workQueue.emplace(ParamState::WQKey{!VN_IS(newModp, Iface), newModp->level()},
                                      newModp);

                    // Add to the hierarchy registry
                    m_state.m_parentps[newModp].push_back(modp);

                    // Eagerly specialize nested iface cells, even when the parent uses defaults,
                    // so their types have correct widths before sibling module cells run.
                    if (VN_IS(newModp, Iface)) { specializeNestedIfaceCells(newModp); }
                }
            }
            m_scopeRefps.clear();
        }

        m_iterateModule = false;
    }

    // Extract the base reference name from a dotted VarXRef (e.g., "iface.FOO" -> "iface")
    static string getRefBaseName(const AstVarXRef* refp) {
        const string dotted = refp->dotted();
        if (dotted.empty()) return "";
        return dotted.substr(0, dotted.find('.'));
    }

    // Debug-only diagnostic (requires --debugi-V3Param 9).
    // Walks parentModp looking for RefDTypes or VarRefs whose typedef,
    // refDType, or variable target is still owned by templateModp (the
    // unspecialized interface template).  Any such "leak" indicates a
    // pointer that was not properly redirected to the clone during
    // deparameterization.  Logs each leak with ancestry for triage.
    void logTemplateLeakRefs(AstNodeModule* parentModp, AstNodeModule* templateModp,
                             const char* stage, AstNode* contextp) {
        if (debug() < 9 || !parentModp || !templateModp || !VN_IS(templateModp, Iface)) return;
        // LCOV_EXCL_START  // Debug-only diagnostic
        int leakCount = 0;
        const auto ancestryOf = [](const AstNode* nodep) {
            string ancestry;
            for (const AstNode* curp = nodep; curp; curp = curp->backp()) {
                if (!ancestry.empty()) ancestry += "<-";
                ancestry += curp->typeName();
                if (VN_IS(curp, NodeModule) || VN_IS(curp, Netlist) || VN_IS(curp, TypeTable)) {
                    break;
                }
            }
            return ancestry;
        };

        parentModp->foreach([&](AstRefDType* refp) {
            if (refp->typedefp()) {
                AstNodeModule* const tdOwnerp
                    = V3LinkDotIfaceCapture::findOwnerModule(refp->typedefp());
                if (tdOwnerp == templateModp) {
                    ++leakCount;
                    UINFO(9, "TEMPLATE-LEAK "
                                 << stage << " parent=" << parentModp->prettyNameQ()
                                 << " template=" << templateModp->prettyNameQ() << " contextType="
                                 << (contextp ? contextp->typeName() : string("<null>"))
                                 << " contextName="
                                 << (contextp ? contextp->prettyNameQ() : "'<null>'")
                                 << " leak=REFDTYPE typedef owner" << " ref=<"
                                 << AstNode::nodeAddr(refp) << ">" << " refName="
                                 << refp->prettyNameQ() << " ancestry=" << ancestryOf(refp));
                }
            }
            if (refp->refDTypep()) {
                AstNodeModule* const rdOwnerp
                    = V3LinkDotIfaceCapture::findOwnerModule(refp->refDTypep());
                if (rdOwnerp == templateModp) {
                    ++leakCount;
                    UINFO(9, "TEMPLATE-LEAK "
                                 << stage << " parent=" << parentModp->prettyNameQ()
                                 << " template=" << templateModp->prettyNameQ() << " contextType="
                                 << (contextp ? contextp->typeName() : string("<null>"))
                                 << " contextName="
                                 << (contextp ? contextp->prettyNameQ() : "'<null>'")
                                 << " leak=REFDTYPE refDType owner" << " ref=<"
                                 << AstNode::nodeAddr(refp) << ">" << " refName="
                                 << refp->prettyNameQ() << " ancestry=" << ancestryOf(refp));
                }
            }
        });

        parentModp->foreach([&](AstVarRef* varrefp) {
            if (!varrefp->varp()) return;
            AstNodeModule* const varOwnerp
                = V3LinkDotIfaceCapture::findOwnerModule(varrefp->varp());
            if (varOwnerp != templateModp) return;
            ++leakCount;
            UINFO(9, "TEMPLATE-LEAK "
                         << stage << " parent=" << parentModp->prettyNameQ()
                         << " template=" << templateModp->prettyNameQ()
                         << " contextType=" << (contextp ? contextp->typeName() : string("<null>"))
                         << " contextName=" << (contextp ? contextp->prettyNameQ() : "'<null>'")
                         << " leak=VARREF target owner" << " ref=<" << AstNode::nodeAddr(varrefp)
                         << ">" << " var=" << varrefp->prettyNameQ()
                         << " ancestry=" << ancestryOf(varrefp));
        });

        if (leakCount > 0) {
            UINFO(9, "TEMPLATE-LEAK summary stage='"
                         << stage << "' parent=" << parentModp->prettyNameQ()
                         << " template=" << templateModp->prettyNameQ() << " count=" << leakCount);
        }
        // LCOV_EXCL_STOP
    }

    // Flag hierarchical refs, and specparam refs unless allowed, in a parameter value, or in a
    // generate condition. Single top-down pass.
    void checkParamNotHierRecurse(AstNode* nodesp, bool specparamOk = false,
                                  bool underTypeQuery = false, bool genCond = false) {
        for (AstNode* const nodep : VNList<AstNode>{nodesp}) {
            // Refs read only for their type ($bits etc.) are allowed
            const AstAttrOf* const attrp = VN_CAST(nodep, AttrOf);
            const bool childUnderQuery
                = underTypeQuery || (attrp && attrp->attrType().isTypeQuery());
            if (const AstVarXRef* const refp = VN_CAST(nodep, VarXRef)) {
                // Allow hierarchical ref to interface params through interface/modport ports
                // or local interface instances
                bool isIfaceRef = false;
                if (refp->varp() && refp->varp()->isIfaceParam()) {
                    const string refname = getRefBaseName(refp);
                    isIfaceRef
                        = !refname.empty()
                          && (m_ifacePortNames.count(refname) || m_ifaceInstCells.count(refname));
                }
                // A generate condition may also name a parameter in a generate block of this
                // module (IEEE 1800-2023 A.8.4), so only one through an instance
                if (genCond && !isIfaceRef && !underTypeQuery) ++m_statGenCondRefs;
                if (!isIfaceRef && !underTypeQuery && (!genCond || refp->viaInstance())) {
                    if (genCond) {
                        refp->v3warn(HIERPARAM, "Generate conditions cannot use hierarchical"
                                                " values (IEEE 1800-2023 27.5, A.8.4).");
                    } else {
                        refp->v3warn(HIERPARAM, "Parameter values cannot use hierarchical values"
                                                " (IEEE 1800-2023 6.20.2)");
                    }
                }
            } else if (AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
                if (!specparamOk && refp->varp()->varType() == VVarType::SPECPARAM) {
                    refp->v3error("Parameter values and generate conditions cannot use specparam "
                                  << refp->prettyNameQ() << " (IEEE 1800-2023 6.20.5, 27.3)");
                    refp->replaceWith(new AstConst{refp->fileline(), AstConst::Unsized32{}, 1});
                    VL_DO_DANGLING(pushDeletep(refp), refp);
                    continue;
                }
            } else if (AstNodeFTaskRef* const refp
                       = genCond ? nullptr : VN_CAST(nodep, NodeFTaskRef)) {
                if (refp->dotted() != "") {
                    refp->v3error("Parameter values cannot call hierarchical functions"
                                  " (IEEE 1800-2023 6.20.2)");
                    // The function may be unlinked (see ParamTop), so widthing must not see it
                    refp->replaceWith(new AstConst{refp->fileline(), AstConst::Unsized32{}, 1});
                    VL_DO_DANGLING(pushDeletep(refp), refp);
                    continue;
                }
            }
            checkParamNotHierRecurse(nodep->op1p(), specparamOk, childUnderQuery, genCond);
            checkParamNotHierRecurse(nodep->op2p(), specparamOk, childUnderQuery, genCond);
            checkParamNotHierRecurse(nodep->op3p(), specparamOk, childUnderQuery, genCond);
            checkParamNotHierRecurse(nodep->op4p(), specparamOk, childUnderQuery, genCond);
        }
    }

    // For each type query in parameter value 'valuep' of a reference into an instance below
    // this module, as its operand, or anywhere in it if 'anyOperand', specialize the instances
    // on its path now, so it reads the declaration of the instance; widthing the declaration in
    // a module that later instances are copied from would size theirs alike. Return false if a
    // reference is not handled so, and is left to V3LinkDot to relink before the value is
    // evaluated.
    bool specializeTypeQueryRefs(AstNode* valuep, bool anyOperand) {
        std::vector<AstVarXRef*> xrefps;
        bool handled = true;
        valuep->foreach([&](AstAttrOf* attrp) {
            if (!attrp->attrType().isTypeQuery()) return;
            attrp->fromp()->foreach([&](AstVarXRef* xrefp) {
                if (xrefp->dotted().empty()) return;
                if (anyOperand || xrefp == attrp->fromp()) {
                    xrefps.push_back(xrefp);
                } else {
                    handled = false;
                }
            });
        });
        for (AstVarXRef* const xrefp : xrefps) {
            if (!specializeTypeQueryRef(xrefp)) handled = false;
        }
        return handled;
    }
    // The plain instances and variables among the statements of 'modp', and whether it has
    // an interface port, gathered once
    const ModuleItems& moduleItems(const AstNodeModule* modp) {
        const auto pair = m_moduleItems.emplace(modp, ModuleItems{});
        ModuleItems& itemsr = pair.first->second;
        if (!pair.second) return itemsr;
        for (AstNode* stmtp = modp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            if (AstCell* const cellp = VN_CAST(stmtp, Cell)) {
                // An arrayed instance is replaced by its elements
                if (!cellp->rangep() || cellp->arrayIdx() >= 0) {
                    itemsr.m_cells.emplace(cellp->name(), cellp);
                }
            } else if (AstVar* const varp = VN_CAST(stmtp, Var)) {
                itemsr.m_vars.emplace(varp->name(), varp);
                itemsr.m_ifacePorts |= varp->isIfaceRef();
            }
        }
        addScopeNames(itemsr.m_scopeNames, modp->stmtsp());
        return itemsr;
    }
    // Add to 'namesr' the names in the scope of items 'itemsp'
    static void addScopeNames(ScopeNames& namesr, const AstNode* itemsp) {
        const auto addBlock = [&](const string& name, const AstNode* blockItemsp) {
            std::unordered_set<std::string>& itemNamesr = namesr.m_blockItems[name];
            for (const AstNode* itemp = blockItemsp; itemp; itemp = itemp->nextp()) {
                itemNamesr.emplace(itemp->name());
            }
        };
        for (const AstNode* itemp = itemsp; itemp; itemp = itemp->nextp()) {
            if (VN_IS(itemp, Cell)) {
                namesr.m_cells.emplace(itemp->name());
            } else if (const AstGenBlock* const blockp = VN_CAST(itemp, GenBlock)) {
                if (!blockp->name().empty()) addBlock(blockp->name(), blockp->itemsp());
            } else if (const AstNodeBlock* const blockp = VN_CAST(itemp, NodeBlock)) {
                if (!blockp->name().empty()) {
                    addBlock(blockp->name(), blockp->declsp());
                    addBlock(blockp->name(), blockp->stmtsp());
                }
            } else if (const AstGenIf* const ifp = VN_CAST(itemp, GenIf)) {
                // Only the branch that a literal condition selects is built
                const AstConst* const condp = VN_CAST(ifp->condp(), Const);
                if (!condp || !condp->isZero()) addScopeNames(namesr, ifp->thensp());
                if (!condp || condp->isZero()) addScopeNames(namesr, ifp->elsesp());
            } else if (const AstGenCase* const casep = VN_CAST(itemp, GenCase)) {
                for (const AstGenCaseItem* const casItemp : casep->itemspList()) {
                    addScopeNames(namesr, casItemp->itemsp());
                }
            } else if (const AstNodeProcedure* const procp = VN_CAST(itemp, NodeProcedure)) {
                addScopeNames(namesr, procp->stmtsp());
            }
        }
    }
    // Whether a hierarchical name 'name.nextName' at this position continues through something
    // named 'name' in its scope, the module or a generate block enclosing it: an instance, or a
    // named block declaring 'nextName' (IEEE 1800-2023 23.8)
    bool continuesHere(const string& name, const string& nextName) {
        const auto continues = [&](const ScopeNames& namesr) {
            if (namesr.m_cells.count(name)) return true;
            const auto it = namesr.m_blockItems.find(name);
            return it != namesr.m_blockItems.end() && it->second.count(nextName);
        };
        if (continues(moduleItems(m_modp).m_scopeNames)) return true;
        const size_t visible = std::min(m_genScopes.size(), m_genScopesVisible);
        for (size_t i = 0; i < visible; ++i) {
            gatherGenScope(m_genScopes[i]);
            if (continues(m_genScopes[i].m_scopeNames)) return true;
        }
        return false;
    }
    // Gather the instances and names of generate block scope 'scope', once
    void gatherGenScope(GenScope& scope) {
        if (scope.m_cellsFound) return;
        scope.m_cellsFound = true;
        for (AstNode* itemp = scope.m_blockp->itemsp(); itemp; itemp = itemp->nextp()) {
            AstCell* const cellp = VN_CAST(itemp, Cell);
            if (cellp && (!cellp->rangep() || cellp->arrayIdx() >= 0)) {
                scope.m_cells.emplace(cellp->name(), cellp);
            }
        }
        addScopeNames(scope.m_scopeNames, scope.m_blockp->itemsp());
    }
    // The plain instance named 'name' in the innermost generate block enclosing this position
    // that has one, and that block's generate portion of the hierarchy name
    AstCell* genScopeCell(const string& name, string& hierNamer) {
        for (size_t i = std::min(m_genScopes.size(), m_genScopesVisible); i-- > 0;) {
            GenScope& scope = m_genScopes[i];
            gatherGenScope(scope);
            const auto it = scope.m_cells.find(name);
            if (it != scope.m_cells.end()) {
                hierNamer = scope.m_hierName;
                return it->second;
            }
        }
        return nullptr;
    }
    // A type query is to read a declaration of 'modp' in place; keep an unaltered copy of it to
    // specialize from first, unless it is a specialization already
    void keepUnaltered(AstNodeModule* modp) {
        if (!m_processor.isUnspecialized(modp)) return;
        m_processor.keepOriginal(modp);
        // So too the interfaces of its ports, which its declarations may read through them
        if (!moduleItems(modp).m_ifacePorts) return;
        for (const auto& pair : moduleItems(modp).m_vars) {
            const AstIfaceRefDType* const irefp = VN_CAST(pair.second->subDTypep(), IfaceRefDType);
            AstIface* const ifacep = irefp ? irefp->ifaceViaCellp() : nullptr;
            if (ifacep && m_processor.isUnspecialized(ifacep)) {
                m_processor.keepOriginal(ifacep);
            }
        }
    }
    // Link each hierarchical reference in data type 'dtypep' of specialization 'modp', which can
    // only be through one of its interface ports, to the interface it is specialized for, so
    // widthing it reads that. Return false if one is not so; widthing a reference into an
    // instance still to be specialized would size the declaration in the module that instance
    // is specialized from. With 'inPlace', 'modp' is not specialized as its instance overrides
    // nothing, also of its interfaces, so its ports read the interfaces it declares.
    bool relinkPortIfaceRefs(const AstNodeModule* modp, AstNodeDType* dtypep, bool inPlace) {
        return !dtypep->exists([&](AstVarXRef* refp) {
            if (m_processor.isUnspecialized(modp) && !inPlace) return true;
            // Through an element of an interface array port, which all have one interface
            const string& dotted = refp->dotted();
            const auto portIt
                = moduleItems(modp).m_vars.find(dotted.substr(0, dotted.find("__BRA__")));
            if (portIt == moduleItems(modp).m_vars.end()) return true;
            const AstNodeDType* portDTypep = portIt->second->subDTypep();
            if (dotted.find("__BRA__") != string::npos) portDTypep = portDTypep->subDTypep();
            const AstIfaceRefDType* const irefp = VN_CAST(portDTypep, IfaceRefDType);
            AstIface* const ifacep = !irefp    ? nullptr
                                     : inPlace ? irefp->ifacep()
                                               : irefp->ifaceViaCellp();
            if (!ifacep) return true;
            if (m_processor.isUnspecialized(ifacep)) m_processor.keepOriginal(ifacep);
            const auto varIt = moduleItems(ifacep).m_vars.find(refp->name());
            if (varIt == moduleItems(ifacep).m_vars.end()) return true;
            refp->varp(varIt->second);
            return false;
        });
    }
    // The interface instance array of module 'modp' whose element 'name' ('a__BRA__1__KET__', one
    // index per dimension) is, when the array is specialized already but not split yet, or
    // nullptr. Only constant indices within constant ranges name an element, else it is left to
    // V3LinkDot; 'outOfRanger' is set for one outside its dimension's range.
    AstCell* unsplitArrayElemCellp(const AstNodeModule* modp, const string& name,
                                   bool& outOfRanger) {
        const string bra{"__BRA__"};
        const string ket{"__KET__"};
        const size_t braPos = name.find(bra);
        if (braPos == string::npos) return nullptr;
        const string arrayName = name.substr(0, braPos);
        for (AstNode* stmtp = modp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            AstCell* const cellp = VN_CAST(stmtp, Cell);
            if (!cellp || !cellp->rangep() || cellp->name() != arrayName) continue;
            if (!VN_IS(cellp->modp(), Iface) || cellp->paramsp()
                || m_processor.isUnspecialized(cellp->modp())) {
                return nullptr;
            }
            size_t pos = braPos;
            for (AstRange* rangep = cellp->rangep(); rangep;
                 rangep = VN_AS(rangep->nextp(), Range)) {
                if (name.compare(pos, bra.size(), bra) != 0) return nullptr;
                pos += bra.size();
                const size_t ketPos = name.find(ket, pos);
                if (ketPos == string::npos) return nullptr;
                string digits = name.substr(pos, ketPos - pos);
                pos = ketPos + ket.size();
                // A negative index as AstNode::encodeNumber writes it
                const bool negative = VString::startsWith(digits, "__02D");
                if (negative) digits = digits.substr(std::strlen("__02D"));
                if (digits.empty() || digits.find_first_not_of("0123456789") != string::npos
                    || digits.size() > std::numeric_limits<int64_t>::digits10) {
                    return nullptr;
                }
                // A range not folded yet, e.g. '[-1:0]', is folded now, as when the array is
                // split (see visit(AstCell)); one that does not fold cannot be checked
                if (!VN_IS(rangep->leftp(), Const) || !VN_IS(rangep->rightp(), Const)) {
                    if (m_processor.isUnspecialized(modp)) return nullptr;
                    rangep = VN_AS(V3Width::widthParamsEdit(rangep), Range);
                    if (!VN_IS(rangep->leftp(), Const) || !VN_IS(rangep->rightp(), Const)) {
                        return nullptr;
                    }
                }
                const int64_t index = negative ? -std::stoll(digits) : std::stoll(digits);
                if (index < rangep->loConst() || index > rangep->hiConst()) {
                    outOfRanger = true;
                    return nullptr;
                }
            }
            return pos == name.size() ? cellp : nullptr;
        }
        return nullptr;
    }
    // Whether 'nodep', a data type declared in an interface or a part of it, is the same in every
    // instance: it reads only constants, and local parameters and typedefs whose own data types
    // and values, as written, read only the same. Anything else, also any parameter, function or
    // hierarchical reference, may read the interface's parameters or interfaces, or be one of its
    // own types. 'outside' is for a part of a typedef declared outside the interface, in a package
    // or $unit or a class there, which may also be an enum, struct or union type. 'resultsr'
    // holds each declaration checked so, false while it is being checked.
    static bool sameInEveryInstance(const AstNode* nodep, bool outside,
                                    std::unordered_map<const AstNode*, bool>& resultsr) {
        // Whether declaration 'declp' passes 'check', checked once
        const auto declSame = [&](const AstNode* declp, const std::function<bool()>& check) {
            const auto pair = resultsr.emplace(declp, false);
            if (!pair.second) return pair.first->second;
            const bool same = check();
            resultsr[declp] = same;
            return same;
        };
        return nodep->forall([&](const AstNode* np) {
            if (VN_IS(np, Const) || VN_IS(np, Range) || VN_IS(np, BasicDType)
                || VN_IS(np, PackArrayDType) || VN_IS(np, UnpackArrayDType) || VN_IS(np, NodeUniop)
                || VN_IS(np, NodeBiop) || VN_IS(np, NodeTriop) || VN_IS(np, AttrOf)) {
                return true;
            }
            if (outside
                && (VN_IS(np, EnumDType) || VN_IS(np, EnumItem) || VN_IS(np, NodeUOrStructDType)
                    || VN_IS(np, MemberDType))) {
                return true;
            }
            // An unpacked array of constant range, e.g. '[2]', not a dynamic, associative or
            // queue one
            if (const AstBracketArrayDType* const arrp = VN_CAST(np, BracketArrayDType)) {
                return VN_IS(arrp->elementsp(), Const) || VN_IS(arrp->elementsp(), Range);
            }
            if (const AstRefDType* const refp = VN_CAST(np, RefDType)) {
                AstTypedef* const typedefp = refp->typedefp();
                if (!typedefp || refp->paramsp() || !typedefp->childDTypep()) return false;
                const AstNodeModule* ownerp = V3LinkDotIfaceCapture::findOwnerModule(typedefp);
                while (const AstClass* const classp = VN_CAST(ownerp, Class)) {
                    ownerp = V3LinkDotIfaceCapture::findOwnerModule(classp->aboveLoopp());
                }
                const bool declOutside = VN_IS(ownerp, Package);
                // One of the interface only sizes something, e.g. '$bits(t)', as a type read
                // from the interface would stay one of its declarations
                if (!declOutside && !VN_IS(refp->backp(), AttrOf)) return false;
                return declSame(typedefp, [&]() {
                    return sameInEveryInstance(typedefp->childDTypep(), declOutside, resultsr);
                });
            }
            if (const AstClassOrPackageRef* const refp = VN_CAST(np, ClassOrPackageRef)) {
                return !refp->paramsp();
            }
            if (const AstVarRef* const refp = VN_CAST(np, VarRef)) {
                // Its value and its data type as written, which sizes and converts the value
                const AstVar* const varp = refp->varp();
                if (varp->varType() != VVarType::LPARAM || !varp->valuep()
                    || !varp->childDTypep()) {
                    return false;
                }
                return declSame(varp, [&]() {
                    return sameInEveryInstance(varp->childDTypep(), outside, resultsr)
                           && sameInEveryInstance(varp->valuep(), outside, resultsr);
                });
            }
            return false;
        });
    }
    // The module whose declarations an interface instance 'cellp' a type query reads has: its
    // own, or, for one with its defaults left to its turn (see deparamIfaceCellEarly) and no
    // interface port, the default clone it is then specialized to
    AstNodeModule* defaultsModp(const AstCell* cellp) {
        AstNodeModule* const modp = cellp->modp();
        if (cellp->paramsp() || !m_processor.isUnspecialized(modp)) return modp;
        for (const AstPin* const pinp : cellp->pinspList()) {
            if (pinp->modVarp() && pinp->modVarp()->isIfaceRef()) return modp;
        }
        return m_processor.ifaceDefaultClone(VN_AS(modp, Iface));
    }
    // Specialize the instances on the path of type query reference 'xrefp', a plain instance in
    // each module from this one, or a generate block enclosing it, down, and link it to their
    // declaration. A module read in place that is not a specialization keeps an unaltered copy
    // for the specializations still to come, also when the reference is left to V3LinkDot.
    bool specializeTypeQueryRef(AstVarXRef* xrefp) {
        std::deque<string> names = VString::split(xrefp->dotted(), '.');
        // A path from $root, when this module is the top, or from the name of this module,
        // unless it continues through something of that name in the scope here, starts at this
        // module, as V3LinkDot resolves it (IEEE 1800-2023 23.6, 23.8)
        if (names.size() > 1 && names[0] == "$root" && m_modp->isTop()
            && names[1] == m_modp->origName()) {
            names.erase(names.begin(), names.begin() + 2);
        } else if (!names.empty() && names[0] == m_modp->origName()
                   && !continuesHere(names[0], names.size() > 1 ? names[1] : xrefp->name())) {
            names.pop_front();
        }
        AstNodeModule* modp = m_modp;
        bool first = true;
        // Whether the last instance, connected to interfaces, is not specialized, as it overrides
        // nothing, so its declarations are read in place
        bool inPlace = false;
        for (const string& name : names) {
            // Below a module not specialized, its instances are shared with the specializations
            // still to be copied from it
            const bool shared = modp != m_modp && m_processor.isUnspecialized(modp);
            string hierName;  // Generate portion of the hierarchy name of the instance
            AstCell* cellp = first ? genScopeCell(name, hierName) : nullptr;
            first = false;
            // An element of an interface instance array not split yet, in a module visited
            // already, is of the module of the whole array, if the index is in its range
            if (!cellp && modp != m_modp) {
                bool outOfRange = false;
                cellp = unsplitArrayElemCellp(modp, name, outOfRange);
                if (outOfRange) {
                    // No such instance (IEEE 1800-2023 23.6), so not to be widthed
                    xrefp->v3error("Selection index out of range of interface array: "
                                   << xrefp->prettyNameQ() << " (IEEE 1800-2023 23.6)");
                    xrefp->replaceWith(new AstConst{xrefp->fileline(), AstConst::BitFalse{}});
                    VL_DO_DANGLING(pushDeletep(xrefp), xrefp);
                    return false;
                }
            }
            if (!cellp) {
                const ModuleItems& items = moduleItems(modp);
                const auto it = items.m_cells.find(name);
                if (it == items.m_cells.end()) {
                    // In a generate condition, through an interface port of an instance below,
                    // the interface the instance is specialized for, or, read in place, the one
                    // the port declares; so too through a port of this module, which is a
                    // specialization connected to its interfaces. A parameter value is left to
                    // V3LinkDot, as before.
                    if (!(m_inGenerateCond || m_inCellParams)) return false;
                    if (modp == m_modp && !m_inGenerateCond && !m_inDeclTypeQuery) return false;
                    const auto varIt = items.m_vars.find(name);
                    const AstIfaceRefDType* const irefp
                        = varIt == items.m_vars.end()
                              ? nullptr
                              : VN_CAST(varIt->second->subDTypep(), IfaceRefDType);
                    AstIface* const ifacep = !irefp    ? nullptr
                                             : inPlace ? irefp->ifacep()
                                                       : irefp->ifaceViaCellp();
                    if (!ifacep || (m_processor.isUnspecialized(modp) && !inPlace)) return false;
                    if (modp == m_modp && m_processor.isUnspecialized(ifacep)) return false;
                    if (m_processor.isUnspecialized(ifacep)) m_processor.keepOriginal(ifacep);
                    modp = ifacep;
                    inPlace = false;
                    continue;
                }
                cellp = it->second;
            }
            if (cellp->modp()->hierBlock()) return false;
            // Its declarations are read in place unless it is specialized here, also by the
            // reference left to V3LinkDot, so first keep its module unaltered
            keepUnaltered(cellp->modp());
            if (VN_IS(cellp->modp(), Iface)) {
                // A parameter of this module is left to V3LinkDot, which relinks it to the
                // specialization
                if (!m_inGenerateCond && !m_inCellParams) return false;
                // In a generate condition, needed now, an interface instance is read in its
                // specialization, one of this module made now, as when it is reached, and one
                // nested in an interface with that (see specializeNestedIfaceCells). One below a
                // module is specialized with it, still to come
                // One below a module with its defaults is specialized to its default clone now,
                // as in its turn, as may be one this module would leave to its turn
                const bool specialized
                    = modp == m_modp ? deparamIfaceCellEarly(cellp, hierName) : !cellp->paramsp();
                if (specialized && modp != m_modp && !shared
                    && m_processor.isUnspecialized(cellp->modp())) {
                    m_processor.nodeDeparam(cellp, cellp->modp(), modp,
                                            modp->someInstanceName() + hierName);
                }
                if (!specialized && m_typeQueryQuiet) return false;
                // Unless it is of a type the same in every instance, as written (reading it in
                // place may have widthed it), which is then read in place, as before
                if (!specialized && &name == &names.back()) {
                    const AstNodeModule* const srcModp
                        = cellp->modp()->user3p() ? VN_AS(cellp->modp()->user3p(), NodeModule)
                                                  : cellp->modp();
                    const VarsByName& vars = moduleItems(srcModp).m_vars;
                    const auto varIt = vars.find(xrefp->name());
                    std::unordered_map<const AstNode*, bool> results;
                    if (varIt != vars.end() && varIt->second->childDTypep()
                        && sameInEveryInstance(varIt->second->childDTypep(), false, results)) {
                        return false;
                    }
                }
                if (!specialized) {
                    xrefp->v3warn(E_UNSUPPORTED,
                                  "Unsupported: Type query in a "
                                      << (m_inGenerateCond ? "generate condition"
                                                           : "parameter value of an instance")
                                      << " through an interface instance that "
                                         "cannot be specialized yet: "
                                      << xrefp->prettyNameQ() << ".");
                    return false;
                }
                modp = defaultsModp(cellp);
                inPlace = false;
                continue;
            }
            // An instance connected to an interface is specialized for it, after it, so specialize
            // the interfaces of this module it connects to first
            const bool ifacePorts = moduleItems(cellp->modp()).m_ifacePorts;
            const bool specialized = !m_processor.isUnspecialized(cellp->modp());
            if (!VN_IS(cellp->modp(), Module)) return false;
            if (ifacePorts && !specialized && (modp != m_modp || !specializePortIfaces(cellp))) {
                // Its declarations in the module it is specialized from read the defaults, which
                // matters unless the one queried has a type that what it overrides cannot change
                // One through an element of an interface array port cannot be read at all
                const bool ifacesChanged = !ifacesDefault(cellp);
                if (m_typeQueryQuiet) return false;
                if (&name == &names.back() && unlinkedVar(cellp->modp(), xrefp->name())
                    && (cellp->paramsp() || ifacesChanged
                        || !linkUnlinkedInPlace(cellp->modp(), xrefp->name()))) {
                    unsupportedIfaceQuery(xrefp);
                    // Not to be widthed, which it cannot be
                    xrefp->replaceWith(new AstConst{xrefp->fileline(), AstConst::BitFalse{}});
                    VL_DO_DANGLING(pushDeletep(xrefp), xrefp);
                } else if ((cellp->paramsp() || ifacesChanged)
                           && (&name != &names.back()
                               || overrideChanges(cellp, ifacesChanged, xrefp->name()))) {
                    unsupportedIfaceQuery(xrefp);
                } else if (&name == &names.back()) {
                    // Read in place, of a type that what the instance overrides cannot change
                    const VarsByName& vars = moduleItems(cellp->modp()).m_vars;
                    const auto varIt = vars.find(xrefp->name());
                    if (varIt != vars.end()) {
                        m_readsInPlace.push_back({cellp, cellp->modp(), varIt->second});
                    }
                }
                return false;
            }
            // Below this module, a defparam's value is registered when its module is
            // specialized, which is still to come
            if (modp != m_modp) {
                for (const AstPin* const pinp : cellp->paramspList()) {
                    if (!pinp->paramPath().empty()) return false;
                }
            }
            // One with its defaults is specialized too, to its default clone, as the module it
            // is specialized from is retired
            if (specialized) {
                modp = cellp->modp();
            } else if (!shared) {
                // On an error, the instance keeps the module it is specialized from
                m_processor.nodeDeparam(cellp, cellp->modp(), modp,
                                        modp->someInstanceName() + hierName);
                modp = cellp->modp();
                inPlace = ifacePorts && !cellp->paramsp() && m_processor.isUnspecialized(modp);
            } else {
                // So specialize a copy of a shared instance, whose parameter values are read in
                // the shared module, kept unaltered in its turn
                AstCell* const copyp = cellp->cloneTree(false);
                cellp->addNextHere(copyp);
                m_processor.nodeDeparam(copyp, copyp->modp(), modp, modp->someInstanceName());
                modp = copyp->modp();
                VL_DO_DANGLING(pushDeletep(copyp->unlinkFrBack()), copyp);
            }
        }
        const VarsByName& vars = moduleItems(modp).m_vars;
        const auto varIt = vars.find(xrefp->name());
        AstVar* const varp = varIt == vars.end() ? nullptr : varIt->second;
        if (!varp) return false;
        if (AstNodeDType* const dtypep = varp->subDTypep()) {
            // In a specialization, a reference through an element of an interface array port
            // is named now, as when the module is reached, so it can be relinked
            std::vector<AstUnlinkedRef*> unlinkedps;
            dtypep->foreach([&](AstUnlinkedRef* refp) { unlinkedps.push_back(refp); });
            if (!m_processor.isUnspecialized(modp) || inPlace) {
                for (AstUnlinkedRef* const refp : vlstd::reverse_view(unlinkedps)) iterate(refp);
            }
            if (!relinkPortIfaceRefs(modp, varp->subDTypep(), inPlace)) {
                // One through an element of an array, of instances or of interface ports, cannot
                // be read at all
                if (!unlinkedps.empty() && !m_typeQueryQuiet) {
                    xrefp->v3warn(E_UNSUPPORTED,
                                  "Unsupported: Type query of a declaration sized through an "
                                  "element of an array: "
                                      << xrefp->prettyNameQ() << ".");
                    // Not to be widthed, which it cannot be
                    xrefp->replaceWith(new AstConst{xrefp->fileline(), AstConst::BitFalse{}});
                    VL_DO_DANGLING(pushDeletep(xrefp), xrefp);
                }
                return false;
            }
        }
        xrefp->varp(varp);
        // Linked for good, so not to be relinked once generate blocks are built
        xrefp->containsGenBlock(false);
        return true;
    }

    // Deparameterize and constify nested interface cells within ifaceModp.
    void specializeNestedIfaceCells(AstNodeModule* ifaceModp) {
        // Specializing removes the parameters of its nested cells, so a later call, as for each
        // reference to the interface, has nothing to do, until a cell array is split (see
        // visit(AstCell)). Scanning it for each reference would be quadratic.
        if (!m_nestedSpecializedModps.insert(ifaceModp).second) return;
        for (AstNode* const stmtp : ifaceModp->stmtspList()) {
            ++m_statStmtScans;
            AstCell* const nestedCellp = VN_CAST(stmtp, Cell);
            if (!nestedCellp) continue;
            if (!VN_IS(nestedCellp->modp(), Iface)) continue;
            // One with its defaults too, to its default clone, as the definition is retired
            if (!nestedCellp->paramsp() && !m_processor.isUnspecialized(nestedCellp->modp())) {
                continue;
            }

            AstNodeModule* const nestedSrcModp = nestedCellp->modp();
            if (AstNodeModule* const nestedNewModp = m_processor.nodeDeparam(
                    nestedCellp, nestedSrcModp, ifaceModp, ifaceModp->someInstanceName())) {
                if (nestedNewModp != nestedSrcModp) {
                    // Constify the nested clone's params so its types have correct widths.
                    for (AstNode* const sp : nestedNewModp->stmtspList()) {
                        if (AstVar* const varp = VN_CAST(sp, Var)) {
                            if (varp->isParam() && varp->valuep()) {
                                V3Const::constifyParamsEdit(varp);
                                cleanTwoStateParamValue(varp);
                            }
                        }
                    }
                    // Retarget REFDTYPEs in the outer clone to the nested clone's types.
                    if (V3LinkDotIfaceCapture::enabled()) {
                        m_processor.retargetIfaceRefs(ifaceModp, nestedCellp->name());
                    }
                    specializeNestedIfaceCells(nestedNewModp);
                }
            }
        }
    }

    // Check if cell parameters reference interface ports or local interface instances
    bool cellParamsReferenceIfacePorts(AstCell* cellp) {
        if (!cellp->paramsp()) return false;

        for (AstNode* const nodep : cellp->paramspList()) {
            if (AstPin* const pinp = VN_CAST(nodep, Pin)) {
                if (AstNode* const exprp = pinp->exprp()) {
                    if (const AstVarXRef* const refp = VN_CAST(exprp, VarXRef)) {
                        const string refname = getRefBaseName(refp);
                        if (!refname.empty()
                            && (m_ifacePortNames.count(refname)
                                || m_ifaceInstCells.count(refname)))
                            return true;
                    }
                }
            }
        }
        return false;
    }

    // Split interface array port 'portp' into a variable for each of its elements, in the
    // dimensions of 'dtypep' inwards. 'suffix' is the name suffix of the dimensions outside
    // 'dtypep'.
    void expandIfaceArrayPortDimensions(AstVar* portp, AstNodeDType* dtypep,
                                        const std::string& suffix) {
        const AstUnpackArrayDType* const arrp = VN_CAST(dtypep->skipRefp(), UnpackArrayDType);
        // Base case: add the element variable when no dimensions left
        if (!arrp) {
            AstVar* const varp = portp->cloneTree(false);
            varp->user2(false);  // Not visited yet; the clone copied the port's mark
            varp->name(portp->name() + suffix);
            varp->origName(portp->origName() + suffix);
            if (AstNodeDType* const oldp = varp->childDTypep()) {
                VL_DO_DANGLING(pushDeletep(oldp->unlinkFrBack()), oldp);
            }
            varp->dtypep(nullptr);
            varp->childDTypep(portp->subDTypep()->elemDTypep()->cloneTree(false));
            varp->user2(false);  // Not processed yet, though cloned from the processed port
            portp->addNextHere(varp);
            return;
        }

        // Enumerate the current dimension given by 'arrp'
        // Each element is added right after 'portp', so go from right to left,
        // to end with an enumeration from the left index to the right index.
        for (const int n : arrp->declRange().seqRightToLeft()) {
            const std::string s = suffix + "__BRA__" + AstNode::encodeNumber(n) + "__KET__";
            expandIfaceArrayPortDimensions(portp, arrp->subDTypep(), s);
        }
    }

    // Add the elements of instance array 'arrayedCellp' in the dimensions from 'rangep' inwards.
    // 'suffix' and 'idx' are the name suffix and row-major position (each dimension counted from
    // the left) of the dimensions outside 'rangep'. For an array of interfaces, 'ifaceVarp' is
    // the variable referencing the whole array (see V3LinkCells), which is also split into
    // variables referencing the elements.
    void expandCellArrayDimensions(AstCell* arrayedCellp, AstVar* ifaceVarp,
                                   const AstRange* rangep, const std::string& suffix, int idx) {
        // Base case: insert the element when no dimensions left
        if (!rangep) {
            AstCell* const elemp = arrayedCellp->cloneTree(false);
            elemp->name(arrayedCellp->name() + suffix);
            elemp->origName(arrayedCellp->origName() + suffix);
            elemp->arrayIdx(idx);
            arrayedCellp->addNextHere(elemp);
            if (ifaceVarp) {
                AstIfaceRefDType* const irefp
                    = VN_AS(ifaceVarp->subDTypep()->elemDTypep(), IfaceRefDType)->cloneTree(false);
                irefp->cellp(elemp);
                irefp->cellName(elemp->name());
                // Named like the variable of any interface cell (see V3LinkCells)
                AstVar* const varp = ifaceVarp->cloneTree(false);
                varp->name(elemp->name() + "__Viftop");
                varp->origName(elemp->origName() + "__Viftop");
                if (AstNodeDType* const oldp = varp->childDTypep()) {
                    VL_DO_DANGLING(pushDeletep(oldp->unlinkFrBack()), oldp);
                }
                varp->dtypep(nullptr);
                varp->childDTypep(irefp);
                ifaceVarp->addNextHere(varp);
            }
            return;
        }

        // Enumerate the current dimension given by 'rangep'
        // Each element is added right after 'arrayedCellp', so go from right to left,
        // to end with an enumeration from the left index to the right index.
        idx = (idx + 1) * rangep->elementsConst();
        const AstRange* const subRangep = VN_AS(rangep->nextp(), Range);
        for (const int n : rangep->seqRightToLeft()) {
            const std::string s = suffix + "__BRA__" + AstNode::encodeNumber(n) + "__KET__";
            expandCellArrayDimensions(arrayedCellp, ifaceVarp, subRangep, s, --idx);
        }
    }

    // The specializer of interface instances for ParamProcessor::linkIfaceTypeQueries: an
    // instance of the module visited as deparamIfaceCellEarly specializes it, others only when
    // their parameter values are all constants
    ParamProcessor::IfaceSpecializer ifaceSpecializer() {
        return [this](AstCell* cellp, AstNodeModule* parentModp) {
            if (parentModp == m_modp) return deparamIfaceCellEarly(cellp, "");
            return m_processor.specializeConstIfaceCell(cellp, parentModp);
        };
    }
    // Deparameterize interface instance 'cellp' now, if it can be; return whether it is
    // specialized
    bool deparamIfaceCellEarly(AstCell* cellp, const string& hierName) {
        // One with its defaults is specialized too, to its default clone
        const bool defaults = !cellp->paramsp();
        if (defaults && !m_processor.isUnspecialized(cellp->modp())) return true;
        // A pin through a generate block is only linked once the block is elaborated. One with
        // its defaults is then left to its turn, its declarations reading the same.
        for (AstPin* const pinp : VNList<AstPin>{cellp->pinsp()}) {
            if (unlinkedGenBlockPinRef(pinp->exprp())) return defaults;
        }
        if (cellParamsReferenceIfacePorts(cellp)) return false;
        AstNodeModule* const srcModp = cellp->modp();
        AstNodeModule* const newModp = m_processor.nodeDeparam(
            cellp, srcModp, m_modp, m_modp->someInstanceName() + hierName);
        // Retarget template REFDTYPEs to the clone's types.
        if (V3LinkDotIfaceCapture::enabled() && cellp->modp() != srcModp) {
            m_processor.retargetIfaceRefs(m_modp, cellp->name());
        }
        // Specialize nested iface cells even when the parent uses default parameters.
        if (newModp) specializeNestedIfaceCells(newModp);
        return !cellp->paramsp();
    }
    // Whether the interfaces instance 'cellp' connects to are all plain instances of this module
    // with their default parameters, so its declarations read the same in the module it is
    // specialized from
    bool ifacesDefault(const AstCell* cellp) {
        for (const AstPin* const pinp : cellp->pinspList()) {
            if (!pinp->modVarp() || !pinp->modVarp()->isIfaceRef()) continue;
            // Also an element of an interface instance array or the whole array
            const AstNode* exprp = pinp->exprp();
            if (const AstSelBit* const selp = VN_CAST(exprp, SelBit)) exprp = selp->fromp();
            const AstNodeVarRef* const refp = VN_CAST(exprp, NodeVarRef);
            if (!refp || !refp->varp() || refp->varp()->isIO()) return false;
            const AstNodeDType* dtypep = refp->varp()->subDTypep();
            if (dtypep && !VN_IS(dtypep, IfaceRefDType)) dtypep = dtypep->subDTypep();
            const AstIfaceRefDType* const irefp = VN_CAST(dtypep, IfaceRefDType);
            const AstCell* const ifaceCellp = irefp ? irefp->cellp() : nullptr;
            if (!ifaceCellp || ifaceCellp->paramsp()
                || ifaceCellp->modp()->name() != ifaceCellp->modp()->origName()) {
                return false;
            }
        }
        return true;
    }
    // The typedefs and type parameters declared anywhere in 'modp', gathered once
    const std::unordered_set<const AstNode*>& typeDecls(const AstNodeModule* modp) {
        moduleItems(modp);  // So the entry exists
        ModuleItems& itemsr = m_moduleItems.at(modp);
        if (!itemsr.m_typeDeclsFound) {
            itemsr.m_typeDeclsFound = true;
            modp->foreach([&](const AstNode* np) {
                if (VN_IS(np, Typedef) || VN_IS(np, ParamTypeDType)) {
                    itemsr.m_typeDecls.emplace(np);
                }
            });
        }
        return itemsr.m_typeDecls;
    }
    // Whether the data type of variable 'name' of the module of instance 'cellp' may depend on
    // a parameter the instance overrides, or, if 'ifacesChanged', on its interfaces
    bool overrideChanges(const AstCell* cellp, bool ifacesChanged, const string& name) {
        // Its declarations as written, which reading them in place may have widthed
        const AstNodeModule* const srcModp
            = cellp->modp()->user3p() ? VN_AS(cellp->modp()->user3p(), NodeModule) : cellp->modp();
        const VarsByName& vars = moduleItems(srcModp).m_vars;
        const auto it = vars.find(name);
        if (it == vars.end() || !it->second->subDTypep()) return true;
        // The parameters it overrides, of the module as written, not others of their names
        std::unordered_set<std::string> overridden;
        std::unordered_set<const AstVar*> overriddenVars;
        for (const AstPin* const pinp : cellp->paramspList()) {
            if (pinp->modPTypep()) {
                // A type parameter, declared in the module (see below)
                overridden.emplace(pinp->modPTypep()->name());
                continue;
            }
            const string& paramName = pinp->modVarp() ? pinp->modVarp()->name() : pinp->name();
            overridden.emplace(paramName);
            const auto paramIt = vars.find(paramName);
            if (paramIt == vars.end()) return true;  // Not known which, so maybe any
            overriddenVars.emplace(paramIt->second);
        }
        // The data type, and the values of the parameters it refers to, in turn
        std::vector<const AstNode*> pending{it->second->subDTypep()};
        std::unordered_set<const AstVar*> seen;
        std::unordered_set<const AstNode*> seenTypes;  // Also the functions called
        std::unordered_set<const AstVar*> functionVars;  // The variables of those functions
        bool changes = false;
        while (!pending.empty() && !changes) {
            const AstNode* const nodep = pending.back();
            pending.pop_back();
            nodep->foreach([&](const AstNode* np) {
                if (changes) return;
                if (const AstVarRef* const refp = VN_CAST(np, VarRef)) {
                    const AstVar* const varp = refp->varp();
                    if (varp && functionVars.count(varp)) {
                    } else if (!varp || !varp->isParam() || overriddenVars.count(varp)) {
                        changes = true;
                    } else if (varp->valuep() && seen.insert(varp).second) {
                        pending.push_back(varp->valuep());
                    }
                } else if (VN_IS(np, VarXRef) || VN_IS(np, UnlinkedRef)) {
                    // Through an interface port, which only its interface can change, or an
                    // instance specialized with this one, also an element of an array of them
                    const AstVarXRef* const xrefp = VN_CAST(np, VarXRef);
                    const string dotted = xrefp ? xrefp->dotted() : "";
                    const auto portIt = vars.find(dotted.substr(0, dotted.find('.')));
                    const bool viaPort = portIt != vars.end() && portIt->second->isIfaceRef();
                    changes = ifacesChanged || (!viaPort && !overridden.empty());
                } else if (const AstRefDType* const refp = VN_CAST(np, RefDType)) {
                    // A type of a package or class, which the instance cannot change, or one
                    // declared in its module, in turn
                    const AstNode* const targetp
                        = refp->typedefp() ? static_cast<const AstNode*>(refp->typedefp())
                                           : refp->refDTypep();
                    if (refp->classOrPackagep() || refp->classOrPackageOpp()) {
                        // Unless one of a class it parameterizes
                        changes = refp->paramsp();
                    } else if (!targetp || refp->paramsp()) {
                        changes = true;
                    } else if (VN_IS(targetp, ParamTypeDType) && overridden.count(targetp->name())
                               && typeDecls(srcModp).count(targetp)) {
                        changes = true;
                    } else if (typeDecls(srcModp).count(targetp)) {
                        if (seenTypes.insert(targetp).second) pending.push_back(targetp);
                    } else {
                        // Declared elsewhere, e.g. in an interface, which only it can change
                        changes = ifacesChanged;
                    }
                } else if (const AstNodeFTaskRef* const ftaskRefp = VN_CAST(np, NodeFTaskRef)) {
                    // A function called, in turn, reading its own variables
                    const AstNodeFTask* const ftaskp = ftaskRefp->taskp();
                    changes = !ftaskp;
                    if (ftaskp && seenTypes.insert(ftaskp).second) {
                        ftaskp->foreach([&](const AstVar* varp) { functionVars.emplace(varp); });
                        pending.push_back(ftaskp);
                    }
                } else {
                    // Not resolved yet, so maybe anything
                    changes = VN_IS(np, Dot) || VN_IS(np, ParseRef);
                }
            });
        }
        return changes;
    }
    // Whether variable 'name' of 'modp' has a reference in its data type still to be named
    bool unlinkedVar(const AstNodeModule* modp, const string& name) {
        const VarsByName& vars = moduleItems(modp).m_vars;
        const auto it = vars.find(name);
        return it != vars.end() && it->second->subDTypep()
               && it->second->subDTypep()->exists([](const AstUnlinkedRef*) { return true; });
    }
    // Name the references through an element of an interface array port in declaration 'name'
    // of 'modp', not specialized as its instance overrides nothing, also of its interfaces, and
    // link them to the interfaces its ports declare, so it can be read in place. Return false
    // if one is not through such a port.
    bool linkUnlinkedInPlace(AstNodeModule* modp, const string& name) {
        AstNodeDType* const dtypep = moduleItems(modp).m_vars.find(name)->second->subDTypep();
        std::vector<AstUnlinkedRef*> unlinkedps;
        dtypep->foreach([&](AstUnlinkedRef* refp) { unlinkedps.push_back(refp); });
        for (AstUnlinkedRef* const refp : vlstd::reverse_view(unlinkedps)) iterate(refp);
        return relinkPortIfaceRefs(modp, dtypep, true);
    }
    // Report type query 'xrefp' through an instance connected to an interface, which it cannot
    // be specialized for yet
    static void unsupportedIfaceQuery(AstVarXRef* xrefp) {
        xrefp->v3warn(E_UNSUPPORTED, "Unsupported: Type query through an instance connected to an "
                                     "interface that cannot be specialized yet: "
                                         << xrefp->prettyNameQ() << ".");
    }
    // Specialize the interface instances of this module that the ports of instance 'cellp'
    // connect to, as they are when reached, so 'cellp' can be specialized now. Return false if a
    // port connects to something else, or an interface instance cannot be specialized yet.
    bool specializePortIfaces(AstCell* cellp) {
        for (AstPin* const pinp : VNList<AstPin>{cellp->pinsp()}) {
            if (!pinp->modVarp() || !pinp->modVarp()->isIfaceRef()) continue;
            // One through a generate block built already, whose interfaces are specialized
            const bool viaGenBlock = unlinkedGenBlockPinRef(pinp->exprp());
            if (!ParamProcessor::relinkGenBlockPin(m_modp, pinp->exprp())) return false;
            // An element of an interface instance array, split into its instances by now
            if (AstSelBit* const selp = VN_CAST(pinp->exprp(), SelBit)) {
                // The index may be a constant expression, e.g. '-2'
                V3Const::constifyParamsEdit(selp->bitp());
                const AstConst* const idxp = VN_CAST(selp->bitp(), Const);
                const AstVarRef* const arrRefp = VN_CAST(selp->fromp(), VarRef);
                if (!idxp || !arrRefp || !arrRefp->varp()->isIfaceArraySplit()) return false;
                static const string topSuffix = "__Viftop";
                const string& arrName = arrRefp->varp()->name();
                if (!VString::endsWith(arrName, topSuffix)) return false;
                const string elemName = arrName.substr(0, arrName.size() - topSuffix.size())
                                        + "__BRA__" + AstNode::encodeNumber(idxp->toSInt())
                                        + "__KET__";
                const ModuleItems& items = moduleItems(m_modp);
                const auto it = items.m_cells.find(elemName);
                if (it == items.m_cells.end() || !deparamIfaceCellEarly(it->second, "")) {
                    return false;
                }
                continue;
            }
            const AstNodeVarRef* const refp = VN_CAST(pinp->exprp(), NodeVarRef);
            if (!refp) return false;
            // A whole interface instance array, split into its instances by now
            if (AstUnpackArrayDType* const arrayp
                = VN_CAST(refp->varp()->subDTypep(), UnpackArrayDType)) {
                if (!refp->varp()->isIfaceArraySplit()) return false;
                // The bounds may be constant expressions, e.g. '-2:-3'
                V3Const::constifyParamsEdit(arrayp->rangep());
                static const string topSuffix = "__Viftop";
                const string& arrName = refp->varp()->name();
                if (!VString::endsWith(arrName, topSuffix)) return false;
                const string prefix = arrName.substr(0, arrName.size() - topSuffix.size());
                const ModuleItems& items = moduleItems(m_modp);
                for (int idx = arrayp->lo(); idx <= arrayp->hi(); ++idx) {
                    const auto it = items.m_cells.find(prefix + "__BRA__"
                                                       + AstNode::encodeNumber(idx) + "__KET__");
                    if (it == items.m_cells.end() || !deparamIfaceCellEarly(it->second, "")) {
                        return false;
                    }
                }
                continue;
            }
            const AstIfaceRefDType* const irefp
                = VN_CAST(refp->varp()->subDTypep(), IfaceRefDType);
            if (!irefp) return false;
            // An interface port of this module is specialized with it
            if (refp->varp()->isIO()) continue;
            AstCell* const ifaceCellp = irefp->cellp();
            if (!ifaceCellp) return false;
            if (viaGenBlock) {
                if (ifaceCellp->paramsp()) return false;
                continue;
            }
            const ModuleItems& items = moduleItems(m_modp);
            const auto it = items.m_cells.find(ifaceCellp->name());
            if (it == items.m_cells.end() || it->second != ifaceCellp) return false;
            if (!deparamIfaceCellEarly(ifaceCellp, "")) return false;
        }
        return true;
    }

    // A generic visitor for cells and class refs
    void visitCellOrClassRef(AstNode* nodep, bool isIface) {
        // Must do ifaces first, so push to list and do in proper order
        m_genHierNames.emplace(nodep, m_generateHierName);

        // A type query of a member of another instance in a parameter value of this one reads
        // the declaration of that instance's specialization, made now, as for a parameter of
        // this module; read in the module it is specialized from, widthing it would size the
        // declaration in every specialization still to be made from that module
        if (AstCell* const cellp = VN_CAST(nodep, Cell)) {
            VL_RESTORER(m_inCellParams);
            m_inCellParams = true;
            for (AstPin* const pinp : cellp->paramspList()) {
                if (!pinp->exprp()) continue;
                specializeTypeQueryRefs(pinp->exprp(), false);
                m_processor.linkIfaceTypeQueries(pinp->exprp(), m_modp, ifaceSpecializer());
            }
        }
        // Deparameterize iface cells early so types are available for lparams.
        if (isIface && VN_CAST(nodep, Cell)) {
            deparamIfaceCellEarly(VN_AS(nodep, Cell), m_generateHierName);
        }

        // Visit parameters in the instantiation.
        iterateChildren(nodep);
        // A generate condition is folded and deleted before the drain loop runs, so
        // queueing from one only leaves a dangling pointer.  See iterateGenerateCond.
        if (!m_inGenerateCond)
            m_cellps.emplace(std::make_pair(!isIface, !m_inClassExtends), nodep);
    }

    // VISITORS
    void visit(AstClassExtends* nodep) override {
        VL_RESTORER(m_inClassExtends);
        m_inClassExtends = true;
        m_processor.visitBaseQueued(true);
        iterateChildren(nodep);
    }
    void visit(AstNodeModule* nodep) override {
        if (nodep->recursiveClone()) nodep->dead(true);  // Fake, made for recursive elimination
        if (nodep->dead()) return;  // Marked by LinkDot (and above)
        UINFO(9, "V3Param: visit module name=" << nodep->prettyNameQ() << " orig='"
                                               << nodep->origName() << "' someInstanceName='"
                                               << nodep->someInstanceName() << "' hasGParam="
                                               << (nodep->hasGParam() ? "yes" : "no")
                                               << " dead=" << (nodep->dead() ? "yes" : "no"));
        if (AstClass* const classp = VN_CAST(nodep, Class)) {
            if (classp->hasGParam()) {
                // Don't enter into a definition.
                // If a class is used, it will be visited through a reference and cloned
                m_state.m_paramClasses.push_back(classp);
                return;
            }
        }

        if (m_iterateModule) {  // Iterating from processWorkQ
            UINFO(4, " MOD-under-MOD.  " << nodep);
            // Delay until current module is done.
            // processWorkQ() (which we are returning to) will process nodep later
            m_state.m_workQueueNext.emplace(
                ParamState::WQKey{!VN_IS(nodep, Iface), nodep->level()}, nodep);
            return;
        }

        // Start traversal at root-like things
        if (nodep->isTop()  // Tops
            || VN_IS(nodep, Class)  //  Moved classes
            || VN_IS(nodep, Package)) {  // Likewise haven't done wrapTopPackages yet
            m_state.m_workQueueNext.emplace(
                ParamState::WQKey{!VN_IS(nodep, Iface), nodep->level()}, nodep);
            processWorkQ();
        }
    }

    bool isCircularType(const AstRefDType* nodep) {
        const auto iter = m_isCircular.emplace(nodep, true);
        if (!iter.second) return iter.first->second;
        if (const AstRefDType* const subDTypep = VN_CAST(nodep->subDTypep(), RefDType)) {
            const bool ret = isCircularType(subDTypep);
            iter.first->second = ret;
            return ret;
        }
        iter.first->second = false;
        return false;
    }

    void visit(AstRefDType* nodep) override {
        const bool isCircular = isCircularType(nodep);
        // A module-body `typedef C#(Cfg)::t alias` the deferred pin/param walk
        // never reached would survive to V3Width unlinked. If its alias chain is
        // broken, run the same deferred resolution here.
        if (!isCircular && nodep->typedefp() && !nodep->skipRefOrNullp()) {
            m_processor.resolveDeferredDotsReachableFrom(nodep, m_modp);
        }
        if (isCircular) {
            nodep->v3error("Typedef's type is circular: " << nodep->prettyName());
        } else if (nodep->typedefp() && nodep->subDTypep()
                   && (VN_IS(nodep->subDTypep()->skipRefOrNullp(), IfaceRefDType)
                       || VN_IS(nodep->subDTypep()->skipRefOrNullp(), ClassRefDType))
                   && !nodep->skipRefp()->user2SetOnce()) {
            // The visit() function for every valid nodep->skipRefp() type below
            // must include a `user2SetOnce()` check to avoid adding duplicate
            // nodes to m_cellps
            iterate(nodep->skipRefp());
        }
        iterateChildren(nodep);
    }
    void visit(AstCell* nodep) override {
        if (nodep->rangep() && nodep->arrayIdx() < 0) {
            // Type check the ranges
            for (AstRange* rangep = nodep->rangep(); rangep;
                 rangep = VN_AS(rangep->nextp(), Range)) {
                rangep = VN_AS(V3Width::widthParamsEdit(rangep), Range);
            }
            // If it's an interface, pick up the corresponding AstIfaceRefDType variable
            AstVar* const ifaceVarp = [&]() -> AstVar* {
                if (!VN_IS(nodep->modp(), Iface)) return nullptr;
                // The variable referencing the whole array, right after the cell (see V3LinkCells)
                AstVar* const varp = VN_CAST(nodep->nextp(), Var);
                UASSERT_OBJ(varp && varp->name() == nodep->name() + "__Viftop", nodep,
                            "No __Viftop variable for interface array");
                return varp;
            }();
            // Expand the instance array into its elements, cells to specialize if nested
            expandCellArrayDimensions(nodep, ifaceVarp, nodep->rangep(), "", 0);
            m_nestedSpecializedModps.erase(m_modp);
            // The elements are plain instances, for type queries through them
            std::unordered_map<std::string, AstCell*>* cellsp = nullptr;
            if (!m_genScopes.empty()) {
                if (m_genScopes.back().m_cellsFound) cellsp = &m_genScopes.back().m_cells;
            } else {
                const auto itemsIt = m_moduleItems.find(m_modp);
                if (itemsIt != m_moduleItems.end()) cellsp = &itemsIt->second.m_cells;
            }
            if (cellsp) {
                const string elemPrefix = nodep->name() + "__BRA__";
                for (AstNode* itemp = nodep->nextp(); itemp; itemp = itemp->nextp()) {
                    AstCell* const elemp = VN_CAST(itemp, Cell);
                    if (!elemp || !VString::startsWith(elemp->name(), elemPrefix)) break;
                    cellsp->emplace(elemp->name(), elemp);
                }
            }
            if (ifaceVarp) {
                ifaceVarp->isIfaceArraySplit(true);
                // Until V3Width removes it, the whole array variable refers to the first
                // element, which is also used for accessing the parameters of the array
                AstCell* const firstp = VN_AS(nodep->nextp(), Cell);
                AstIfaceRefDType* const irefp
                    = VN_AS(ifaceVarp->subDTypep()->elemDTypep(), IfaceRefDType);
                irefp->cellp(firstp);
                irefp->cellName(firstp->name());
                m_ifaceInstCells.emplace(nodep->name(), firstp);
            }
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            // The elements replaced the arrayed cell in place, so will be iterated next.
            return;
        }
        checkParamNotHierRecurse(nodep->paramsp());
        if (VN_IS(nodep->modp(), Iface)) m_ifaceInstCells.emplace(nodep->name(), nodep);
        m_processor.visitScopeItem(nodep, m_genBlockp);
        visitCellOrClassRef(nodep, VN_IS(nodep->modp(), Iface));
    }
    void visit(AstIfaceRefDType* nodep) override {
        nodep->skipRefp()->user2SetOnce();
        if (nodep->ifacep()) visitCellOrClassRef(nodep, true);
    }
    void visit(AstClassRefDType* nodep) override {
        nodep->skipRefp()->user2SetOnce();
        checkParamNotHierRecurse(nodep->paramsp());
        visitCellOrClassRef(nodep, false);
    }
    void visit(AstClassOrPackageRef* nodep) override {
        // If it points to a typedef it is not really a class reference. That typedef will be
        // visited anyway (from its parent node), so even if it points to a parameterized class
        // type, the instance will be created.
        if (!VN_IS(nodep->classOrPackageNodep(), Typedef)) visitCellOrClassRef(nodep, false);
    }

    // Recurse into AstGenBlock as generate blocks aren't flattened until V3Begin::debeginAll,
    // well after V3Param runs
    static void gatherVars(AstNode* stmtsp, bool (*matchp)(const AstVar*), VarsByName& varsr) {
        for (AstNode* const nodep : VNList<AstNode>{stmtsp}) {
            if (AstVar* const varp = VN_CAST(nodep, Var)) {
                // emplace, not assign, so the first declaration of a name wins
                if (matchp(varp)) varsr.emplace(varp->name(), varp);
            } else if (AstGenBlock* const genp = VN_CAST(nodep, GenBlock)) {
                gatherVars(genp->itemsp(), matchp, varsr);
            }
        }
    }
    const VarsByName& modIfaceRefs() {
        if (!m_modIfaceRefsDone) {
            gatherVars(
                m_modp->stmtsp(), [](const AstVar* varp) { return varp->isIfaceRef(); },
                m_modIfaceRefs);
            m_modIfaceRefsDone = true;
        }
        return m_modIfaceRefs;
    }
    const VarsByName& ifaceParams(AstNodeModule* ifacep) {
        const auto pair = m_ifaceParams.emplace(ifacep, VarsByName{});
        if (pair.second) {
            gatherVars(
                ifacep->stmtsp(), [](const AstVar* varp) { return varp->isParam(); },
                pair.first->second);
        }
        return pair.first->second;
    }
    // Resolve a generic-interface 'ifacePort.member' Dot left unlinked by V3LinkDot, now that
    // ifacePort may have been specialized. Returns nullptr if still unresolvable
    AstNode* tryResolveGenericIfaceDot(AstDot* dotp) {
        AstParseRef* const lhsp = VN_CAST(dotp->lhsp(), ParseRef);
        AstParseRef* const rhsp = VN_CAST(dotp->rhsp(), ParseRef);
        if (!lhsp || !rhsp) return nullptr;
        // Always called from visit(AstVar) inside processWorkQ()'s VL_RESTORER(m_modp) scope
        if (VL_UNCOVERABLE(!m_modp)) return nullptr;

        const auto& refVars = modIfaceRefs();
        const auto ifaceVarIt = refVars.find(lhsp->name());
        // V3LinkDot only defers Dots whose lhs is a non-array iface-ref var, so this can't fail
        if (VL_UNCOVERABLE(ifaceVarIt == refVars.end())) return nullptr;
        AstVar* const ifaceVarp = ifaceVarIt->second;
        AstIfaceRefDType* const ifacerefp = VN_CAST(ifaceVarp->subDTypep(), IfaceRefDType);
        if (VL_UNCOVERABLE(!ifacerefp || !ifacerefp->ifacep())) return nullptr;

        const auto& ifaceVars = ifaceParams(ifacerefp->ifacep());
        const auto targetVarIt = ifaceVars.find(rhsp->name());
        if (targetVarIt == ifaceVars.end()) return nullptr;
        AstVar* const targetVarp = targetVarIt->second;
        // processWorkQ() visits interface cells first, so the interface is already constified
        if (VL_UNCOVERABLE(!VN_IS(targetVarp->valuep(), Const))) iterate(targetVarp);
        if (VL_UNCOVERABLE(!targetVarp->valuep() || !VN_IS(targetVarp->valuep(), Const))) {
            return nullptr;  // LCOV_EXCL_LINE
        }
        return targetVarp->valuep()->cloneTree(false);
    }
    void resolveGenericIfaceDotsIn(AstNode* nodep) {
        // Collect first: the deleteTree() below frees a node foreach() would still read from
        std::vector<AstDot*> dotps;
        nodep->foreach([&](AstDot* dotp) { dotps.push_back(dotp); });
        for (AstDot* const dotp : dotps) {
            if (AstNode* const newp = tryResolveGenericIfaceDot(dotp)) {
                dotp->replaceWith(newp);
                VL_DO_DANGLING(dotp->deleteTree(), dotp);
            }
        }
    }

    // Make sure all parameters are constantified
    void visit(AstVar* nodep) override {
        if (nodep->user2SetOnce()) return;  // Process once
        // Interface array port: split it into its elements
        if (nodep->isIfaceRef() && !nodep->isIfaceParent()
            && (VN_IS(nodep->subDTypep()->skipRefp(), UnpackArrayDType)
                || VN_IS(nodep->subDTypep()->skipRefp(), BracketArrayDType))) {
            // Also converts any C-style [N] dimensions, the ranges must be constant
            V3Width::widthParamsEdit(nodep->subDTypep());
            expandIfaceArrayPortDimensions(nodep, nodep->subDTypep(), "");
            nodep->isIfaceArraySplit(true);
            // A top port has no pin to relink the array element type, so specialize it here
            if (m_modp->isTop()) {
                iterate(ParamProcessor::arraySubDTypeDeepp(nodep->subDTypep()));
            }
            // The element variables carry the interface parameters from here on
            AstIfaceRefDType* const irefp = VN_AS(nodep->subDTypep()->elemDTypep(), IfaceRefDType);
            if (irefp->paramsp()) pushDeletep(irefp->paramsp()->unlinkFrBackWithNext());
        }
        // Build cache of interface port names as we encounter them
        if (nodep->isIfaceRef()) {
            m_ifacePortNames.insert(nodep->name());
            m_processor.visitScopeItem(nodep, m_genBlockp);
        }
        iterateChildren(nodep);
        if (nodep->isParam()) {
            checkParamNotHierRecurse(nodep->valuep(), nodep->varType() == VVarType::SPECPARAM);
            if (!nodep->valuep() && !VN_IS(m_modp, Class)) {
                nodep->v3error("Parameter without default value is never given value"
                               << " (IEEE 1800-2023 6.20.1): " << nodep->prettyNameQ());
            } else if (nodep->valuep()) {
                // Resolve now: a sibling cell's pin fold may need this before linkDotParamed
                resolveGenericIfaceDotsIn(nodep->valuep());
                // If the value expression contains a VarXRef to an interface
                // localparam whose value is not yet constant, defer constification
                // to avoid premature widthing with unresolved values (see
                // t_lparam_dep_iface tests).  When the referenced localparam is
                // already const, proceed normally so FUNCREFs with resolved iface
                // param args get folded.
                bool hasUnresolvedLparamXRef = false;
                nodep->valuep()->foreach([&](const AstVarXRef* xrefp) {
                    if (const AstVar* const varp = xrefp->varp()) {
                        if (varp->varType() == VVarType::LPARAM && !VN_IS(varp->valuep(), Const)) {
                            hasUnresolvedLparamXRef = true;
                        }
                    }
                });
                if (hasUnresolvedLparamXRef) return;
                {
                    // A value reading a type query through a type parameter or typedef, e.g.
                    // '$bits(T)', widths it now, as in an instance's parameter value
                    VL_RESTORER(m_inCellParams);
                    VL_RESTORER(m_typeQueryQuiet);
                    m_inCellParams = true;
                    m_typeQueryQuiet = true;
                    specializeDeclTypeQueryRefs(nodep->valuep());
                }
                if (!specializeTypeQueryRefs(nodep->valuep(), false)) {
                    v3Global.rootp()->pushDeferredParamVarp(nodep);
                    return;
                }
                // Defer if value has any unresolved Dot, or references a deferred lparam
                const bool hasDot = nodep->valuep()->exists([](AstDot*) { return true; });
                bool refsDeferred = false;
                if (!hasDot) {
                    const auto& deferredVarps = v3Global.rootp()->deferredParamVarps();
                    nodep->valuep()->foreach([&](const AstVarRef* refp) {
                        if (refsDeferred) return;
                        AstVar* const refVarp = refp->varp();
                        if (refVarp && refVarp->varType() == VVarType::LPARAM
                            && deferredVarps.count(refVarp)) {
                            refsDeferred = true;
                        }
                    });
                }
                if (hasDot || refsDeferred) {
                    v3Global.rootp()->pushDeferredParamVarp(nodep);
                    return;
                }
                // Folded now, also through a function it calls
                m_processor.linkIfaceTypeQueries(nodep->valuep(), m_modp, ifaceSpecializer());
                m_processor.resolveDeferredDotsReachableFrom(nodep, m_modp);
                V3Const::constifyParamsEdit(nodep);
                cleanTwoStateParamValue(nodep);
            }
        }
    }
    void visit(AstParamTypeDType* nodep) override {
        iterateChildren(nodep);
        if (VN_IS(nodep->skipRefOrNullp(), VoidDType)) {
            nodep->v3error("Parameter type without default value is never given value"
                           << " (IEEE 1800-2023 6.20.1): " << nodep->prettyNameQ());
        }
    }
    // Make sure varrefs cause vars to constify before things above
    void visit(AstVarRef* nodep) override {
        // Might jump across functions, so beware if ever add a m_funcp
        if (!nodep->varp()) return;
        iterate(nodep->varp());
        // A parameter of '$' may only be used where a literal '$' may (IEEE 1800-2023 6.20.2.1),
        // so it is replaced by one, for later passes to handle like that literal
        if (nodep->varp()->isParam() && VN_IS(nodep->varp()->valuep(), Unbounded)) {
            nodep->replaceWith(new AstUnbounded{nodep->fileline()});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
    }
    bool ifaceParamReplace(AstVarXRef* nodep, AstNode* candsp) {
        for (AstNode* const candp : VNList<AstNode>{candsp}) {
            if (nodep->name() == candp->name()) {
                if (AstVar* const varp = VN_CAST(candp, Var)) {
                    UINFO(9, "Found interface parameter: " << varp);
                    // The interface may not have been visited yet (it is at a
                    // deeper level in the work queue), so its localparams may
                    // not be constified.  Eagerly constify here so that the
                    // caller's hasUnresolvedLparamXRef check sees a Const.
                    if (varp->isParam() && varp->valuep() && !VN_IS(varp->valuep(), Const)) {
                        V3Const::constifyParamsEdit(varp);
                        cleanTwoStateParamValue(varp);
                    }
                    nodep->varp(varp);
                    return true;
                } else if (const AstPin* const pinp = VN_CAST(candp, Pin)) {
                    UINFO(9, "Found interface parameter: " << pinp);
                    UASSERT_OBJ(pinp->exprp(), pinp, "Interface parameter pin missing expression");
                    nodep->replaceWith(pinp->exprp()->cloneTree(false));
                    VL_DO_DANGLING(pushDeletep(nodep), nodep);
                    return true;
                }
            }
        }
        return false;
    }

    // Return the hierarchical name of the scope of a cell in the current module
    string cellScopeName(const AstCell* cellp) const {
        // Including generate blocks, as defparam paths are matched against it
        const auto it = m_genHierNames.find(cellp);
        return m_modp->someInstanceName()
               + (it != m_genHierNames.end() ? it->second : m_generateHierName);
    }
    void deparamIfaceCellNow(AstCell* cellp) {
        if (!cellp->paramsp()) return;
        if (!VN_IS(cellp->modp(), Iface)) return;
        AstNodeModule* const srcModp = cellp->modp();
        AstNodeModule* const newModp
            = m_processor.nodeDeparam(cellp, srcModp, m_modp, cellScopeName(cellp));
        if (newModp && newModp != srcModp) {
            if (V3LinkDotIfaceCapture::enabled()) {
                m_processor.retargetIfaceRefs(m_modp, cellp->name());
            }
            specializeNestedIfaceCells(newModp);
        }
    }

    void visit(AstVarXRef* nodep) override {
        // Parameters of an interface array are accessed through its first element
        if (nodep->varp() && nodep->varp()->isParam()) {
            const auto it = m_ifaceInstCells.find(nodep->dotted());
            if (it != m_ifaceInstCells.end()) nodep->dotted(it->second->name());
        }
        // Check to see if the scope is just an interface because interfaces are special
        const string dotted = nodep->dotted();
        if (!dotted.empty() && nodep->varp() && nodep->varp()->isParam()) {
            const AstNode* backp = nodep;
            while ((backp = backp->backp())) {
                if (VN_IS(backp, NodeModule)) {
                    UINFO(9, "Hit module boundary, done looking for interface");
                    break;
                }
                if (const AstVar* const varp = VN_CAST(backp, Var)) {
                    if (!varp->isIfaceRef()) continue;
                    // Through all dimensions of an array
                    const AstIfaceRefDType* const ifacerefp
                        = VN_CAST(varp->subDTypep()->elemDTypep(), IfaceRefDType);
                    if (!ifacerefp) continue;
                    // Interfaces passed in on the port map have ifaces
                    if (const AstIface* const ifacep = ifacerefp->ifacep()) {
                        if (dotted == backp->name()) {
                            UINFO(9, "Iface matching scope:  " << ifacep);
                            if (ifaceParamReplace(nodep, ifacep->stmtsp())) {  //
                                return;
                            }
                        }
                    }
                    // Interfaces declared in this module have cells
                    else if (AstCell* const cellp = ifacerefp->cellp()) {
                        if (dotted == cellp->name()) {
                            UINFO(9, "Iface matching scope:  " << cellp);
                            deparamIfaceCellNow(cellp);
                            if (ifaceParamReplace(nodep, cellp->modp()->stmtsp())) {  //
                                return;
                            }
                        }
                    }
                }
            }
            // Fallback: a direct local interface instance ("inst.PARAM"), not reached via a port.
            const auto ifaceCellIt = m_ifaceInstCells.find(dotted);
            if (ifaceCellIt != m_ifaceInstCells.end()) {
                AstCell* const cellp = ifaceCellIt->second;
                deparamIfaceCellNow(cellp);
                ifaceParamReplace(nodep, cellp->modp()->stmtsp());
            }
        }
    }

    void visit(AstDot* nodep) override {
        iterate(nodep->lhsp());
        // Check if it is a reference to a field of a parameterized class.
        // If so, the RHS should be updated, when the LHS is replaced
        // by a class with actual parameter values.
        const AstClass* lhsClassp = nullptr;
        const AstClassOrPackageRef* const classRefp = VN_CAST(nodep->lhsp(), ClassOrPackageRef);
        if (classRefp) lhsClassp = VN_CAST(classRefp->classOrPackageSkipp(), Class);
        AstNode* rhsDefp = nullptr;
        AstClassOrPackageRef* const rhsp = VN_CAST(nodep->rhsp(), ClassOrPackageRef);
        if (rhsp) rhsDefp = rhsp->classOrPackageNodep();
        // The scope of the RHS is the LHS, or the RHS of an LHS chain 'A::B'
        const AstDot* const lhsDotp = VN_CAST(nodep->lhsp(), Dot);
        AstClassOrPackageRef* const scopeRefp
            = VN_CAST(lhsDotp ? lhsDotp->rhsp() : nodep->lhsp(), ClassOrPackageRef);
        if (scopeRefp && rhsp && !m_inGenerateCond) m_scopeRefps.emplace(rhsp, scopeRefp);
        // The RHS with parameters is specialized from the queue, after relinkScopedClassRef
        if (lhsClassp && rhsDefp && !rhsp->paramsp()) {
            m_state.m_dots.push_back(nodep);
            // No need to iterate into rhsp, because there should be nothing to do
        } else {
            iterate(nodep->rhsp());
        }
    }

    // Relink a reference an index reads through generate blocks, found upwards from the
    // innermost named generate block scopep containing it (IEEE 1800-2023 23.8)
    void relinkGenIndexRef(AstVarXRef* xrefp, const AstGenBlock* scopep) {
        if (!unlinkedGenBlockPinRef(xrefp)) return;
        for (; scopep; scopep = m_genBlockParents[scopep]) {
            if (ParamProcessor::relinkGenBlockRef(scopep->itemsp(), xrefp)) return;
        }
        ParamProcessor::relinkGenBlockRef(m_modp->stmtsp(), xrefp);
    }
    void visit(AstUnlinkedRef* nodep) override {
        // An index reading through a generate block, unlinked as alternatives are pruned (see
        // ParamTop), is folded once the blocks are built and the reference relinked to them.
        // A generate condition needs it now, so from the blocks built so far, which precede it.
        if (m_inGenerateCond) {
            nodep->cellrefp()->foreach(
                [&](AstVarXRef* xrefp) { relinkGenIndexRef(xrefp, m_genBlockp); });
        } else if (!m_genBuilt && nodep->cellrefp()->exists([](const AstVarXRef* refp) {
                       return !refp->varp() && refp->containsGenBlock();
                   })) {
            m_genIndexRefps.emplace_back(nodep, m_genBlockp);
            return;
        }
        AstVarXRef* const varxrefp = VN_CAST(nodep->refp(), VarXRef);
        AstNodeFTaskRef* const taskrefp = VN_CAST(nodep->refp(), NodeFTaskRef);
        AstEnumItemRef* const enumrefp = VN_CAST(nodep->refp(), EnumItemRef);
        if (varxrefp) {
            m_unlinkedTxt = varxrefp->dotted();
        } else if (taskrefp) {
            m_unlinkedTxt = taskrefp->dotted();
        } else if (enumrefp) {
            m_unlinkedTxt = enumrefp->dotted();
        } else {
            nodep->v3fatalSrc("Unexpected AstUnlinkedRef node");
            return;
        }
        iterate(nodep->cellrefp());

        if (varxrefp) {
            varxrefp->dotted(m_unlinkedTxt);
        } else if (taskrefp) {
            taskrefp->dotted(m_unlinkedTxt);
        } else {
            enumrefp->dotted(m_unlinkedTxt);
        }
        nodep->replaceWith(nodep->refp()->unlinkFrBack());
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    static void foldDottedIndex(AstNode* indexp, bool required) {
        if (required) {
            V3Const::constifyParamsEdit(indexp);
        } else {
            // The scope selector reports its own diagnostic after name resolution.
            V3Const::constifyParamsNoWarnEdit(indexp);
        }
    }
    static void foldAssertCtlPath(AstNode* nodep) {
        if (AstDot* const dotp = VN_CAST(nodep, Dot)) {
            foldAssertCtlPath(dotp->lhsp());
            foldAssertCtlPath(dotp->rhsp());
        } else if (AstSelBit* const selp = VN_CAST(nodep, SelBit)) {
            foldAssertCtlPath(selp->fromp());
            AstNodeExpr* const indexp = selp->bitp();
            // Leave unsupported calls and names needing relink for the selector diagnostic.
            if (!VN_IS(indexp, Const) && !indexp->exists([](const AstNode* subp) {
                    if (const AstNodeVarRef* const refp = VN_CAST(subp, NodeVarRef)) {
                        return !refp->varp();
                    }
                    if (const AstEnumItemRef* const refp = VN_CAST(subp, EnumItemRef)) {
                        return !refp->itemp();
                    }
                    if (const AstFuncRef* const refp = VN_CAST(subp, FuncRef)) {
                        return !refp->taskp() || V3LinkDot::assertCtlRuntimeIndexNode(refp);
                    }
                    return VN_IS(subp, NodeFTaskRef) || VN_IS(subp, ParseRef) || VN_IS(subp, Dot)
                           || VN_IS(subp, UnlinkedRef);
                })) {
                // Resolve fixed type queries before checking value dependencies.
                V3Width::widthParamsEdit(indexp);
                if (!selp->bitp()->exists([](const AstNode* subp) {
                        return V3LinkDot::assertCtlRuntimeIndexNode(subp);
                    })) {
                    foldDottedIndex(selp->bitp(), false);
                }
            }
        }
    }
    void visit(AstAssertCtlArgs* nodep) override {
        iterateChildren(nodep);
        for (AstNodeExpr* const itemp : nodep->itemspList()) foldAssertCtlPath(itemp);
    }
    void visit(AstCellArrayRef* nodep) override {
        // Multi-dim iface arrays chain multiple selps via nextp(); constify each in place.
        for (AstNode* const sp : nodep->selpList()) foldDottedIndex(sp, true);
        std::vector<int> indices;
        for (AstNode* const sp : nodep->selpList()) {
            const AstConst* const constp = VN_CAST(sp, Const);
            if (!constp) {
                nodep->v3error("Could not expand constant selection inside dotted reference: "
                               << sp->prettyNameQ());
                return;
            }
            indices.push_back(constp->toSInt());
        }
        // Nested iface-array ports may carry a __Viftop suffix that's not in m_unlinkedTxt.
        const string viftopSuffix = "__Viftop";
        const string baseName
            = VString::endsWith(nodep->name(), viftopSuffix)
                  ? nodep->name().substr(0, nodep->name().size() - viftopSuffix.size())
                  : nodep->name();
        const string placeholder = "__BRA__??__KET__";
        size_t pos = m_unlinkedTxt.find(baseName + placeholder);
        // An AstCellArrayRef for an iface-array pin expr (e.g. l1(l2.l1[0])) is visited
        // outside AstUnlinkedRef, so m_unlinkedTxt has no placeholder; V3LinkDot resolves later.
        if (pos == string::npos) {
            UINFO(9, "Skipping unlinked text replacement for " << nodep);
            return;
        }
        pos += baseName.length();
        for (int idx : indices) {
            const string replacement = "__BRA__" + AstNode::encodeNumber(idx) + "__KET__";
            if (m_unlinkedTxt.compare(pos, placeholder.length(), placeholder) != 0) {
                nodep->v3fatalSrc(  // LCOV_EXCL_LINE
                    "Expected placeholder at position in multi-dim iface dotted reference");
                return;
            }
            m_unlinkedTxt.replace(pos, placeholder.length(), replacement);
            pos += replacement.length();
        }
    }

    // Generate Statements

    // Report defparams into a generate branch that is not elaborated, that resolve elsewhere
    static void checkDroppedDefparams(AstNode* nodep) {
        // IEEE 1800-2023 23.10.4.2: Resolved after elaboration, the path names the scope
        // outside the block, but V3LinkDot attached the defparam to an instance in it
        nodep->foreach([](const AstPin* pinp) {
            if (!pinp->defparamGenAlt()) return;
            pinp->v3warn(E_UNSUPPORTED, "Unsupported: defparam into a generate block that is not"
                                        " elaborated, whose path also names a scope outside it"
                                        " (IEEE 1800-2023 23.10.4.2)");
        });
    }

    // Traverse a generate condition (if/case expression, for init/cond/inc).
    //
    // m_cellps assumes a queued ref outlives the drain loop, which holds elsewhere
    // because deletion is deferred.  A generate condition doesn't defer and folds
    // immediately, so we can't queue. Anything queued here would be left dangling.
    // Refs in the surviving arm are queued when it is recursed.
    // A type query in a generate condition of a reference into an instance reads the instance's
    // declaration, as in a parameter value; one not handled so is evaluated as before, as the
    // condition is needed now. One into an element of an instance array names it once its index
    // is.
    void specializeGenCondTypeQueryRefs(AstNode* nodep) {
        std::vector<AstUnlinkedRef*> unlinkedps;
        nodep->foreach([&](AstAttrOf* attrp) {
            if (!attrp->attrType().isTypeQuery()) return;
            attrp->fromp()->foreach([&](AstUnlinkedRef* refp) { unlinkedps.push_back(refp); });
        });
        // Innermost first, as naming one replaces those within it
        for (AstUnlinkedRef* const refp : vlstd::reverse_view(unlinkedps)) iterate(refp);
        specializeTypeQueryRefs(nodep, true);
        // So too a type query a type parameter or typedef of this module the condition reads
        // is, e.g. '$bits(T)' with 'localparam type T = type(u.v)', as widthing the condition
        // widths the type now
        specializeDeclTypeQueryRefs(nodep);
    }
    // Specialize, as specializeTypeQueryRef, the type queries the types in 'nodep' read through
    // this module's type parameters and typedefs. Each is resolved from its declaration, so in
    // the generate blocks enclosing that, not those enclosing 'nodep'.
    void specializeDeclTypeQueryRefs(AstNode* nodep) {
        std::unordered_set<const AstNode*> seen;
        std::vector<std::pair<AstVarXRef*, size_t>> xrefps;
        gatherDeclTypeQueryRefs(nodep, seen, xrefps);
        for (const auto& pair : xrefps) {
            // The declaration is visible here, so the blocks enclosing it are the outermost
            // blocks enclosing this position
            VL_RESTORER(m_genScopesVisible);
            m_genScopesVisible = pair.second;
            VL_RESTORER(m_inDeclTypeQuery);
            m_inDeclTypeQuery = true;
            specializeTypeQueryRef(pair.first);
        }
    }
    // Gather the hierarchical references in type queries of the types the types in 'nodep' read
    // through the type parameters and typedefs of this module, each declaration once, with the
    // number of generate blocks enclosing the declaration of each
    void gatherDeclTypeQueryRefs(AstNode* nodep, std::unordered_set<const AstNode*>& seenr,
                                 std::vector<std::pair<AstVarXRef*, size_t>>& xrefpsr) {
        nodep->foreach([&](AstRefDType* refp) {
            AstNode* const declp
                = refp->typedefp() ? static_cast<AstNode*>(refp->typedefp()) : refp->refDTypep();
            if (!VN_IS(declp, Typedef) && !VN_IS(declp, ParamTypeDType)) return;
            if (!seenr.insert(declp).second) return;
            size_t depth = 0;
            const AstNode* abovep = declp->aboveLoopp();
            for (; abovep && !VN_IS(abovep, NodeModule); abovep = abovep->aboveLoopp()) {
                if (VN_IS(abovep, GenBlock)) ++depth;
            }
            if (abovep != m_modp) return;
            declp->foreach([&](AstRefDType* queryp) {
                if (!queryp->typeofp()) return;
                queryp->typeofp()->foreach([&](AstVarXRef* xrefp) {
                    if (!xrefp->dotted().empty()) xrefpsr.emplace_back(xrefp, depth);
                });
            });
            gatherDeclTypeQueryRefs(declp, seenr, xrefpsr);
        });
        // So too through the body of a constant function called (IEEE 1800-2023 13.4.3)
        nodep->foreach([&](AstNodeFTaskRef* refp) {
            AstNodeFTask* const taskp = refp->taskp();
            if (!taskp || !seenr.insert(taskp).second) return;
            gatherDeclTypeQueryRefs(taskp, seenr, xrefpsr);
        });
    }

    void iterateGenerateCond(AstNode* nodep) {
        VL_RESTORER(m_inGenerateCond);
        m_inGenerateCond = true;
        // A parameter of another instance would read as its module's default. Before
        // iterating, which may replace the condition.
        checkParamNotHierRecurse(nodep, true, false, true);
        specializeGenCondTypeQueryRefs(nodep);
        m_processor.linkIfaceTypeQueries(nodep, m_modp, ifaceSpecializer());
        iterateAndNextNull(nodep);
        // The condition may reference deferred lparams whose Dots are still pending.
        m_processor.resolveDeferredDotsReachableFrom(nodep, m_modp);
    }

    void visit(AstGenIf* nodep) override {
        UINFO(9, "  GENIF " << nodep);
        iterateGenerateCond(nodep->condp());
        // Only specparams: the hierarchical references were checked before iterating
        checkParamNotHierRecurse(nodep->condp(), false, true, true);
        // We suppress errors when widthing params since short-circuiting in
        // the conditional evaluation may mean these error can never occur. We
        // then make sure that short-circuiting is used by constifyParamsEdit.
        V3Width::widthGenerateParamsEdit(nodep);  // Param typed widthing will
                                                  // NOT recurse the body.
        V3Const::constifyGenerateParamsEdit(nodep->condp());  // condp may change
        if (const AstConst* const constp = VN_CAST(nodep->condp(), Const)) {
            // A condition without a known one bit, such as x or z, is false, as for a
            // procedural if (IEEE 1800-2023 12.4); 27.5 does not say how one selects.
            if (AstNode* const keepp
                = (constp->num().isNeqZero() ? nodep->thensp() : nodep->elsesp())) {
                keepp->unlinkFrBackWithNext();
                nodep->replaceWith(keepp);
            } else {
                nodep->unlinkFrBack();
            }
            checkDroppedDefparams(nodep);
            // The kept declarations keep their scope, as a generate if is none
            m_processor.forgetScopes(nodep);
            VL_DO_DANGLING(nodep->deleteTree(), nodep);
            // Normal edit rules will now recurse the replacement
        } else {
            nodep->condp()->v3error("Generate If condition must evaluate to constant");
        }
    }

    void visit(AstGenBlock* nodep) override {
        // Parameter substitution for generated for loops.
        // TODO Unlike generated IF, we don't have to worry about short-circuiting the
        // conditional expression, since this is currently restricted to simple
        // comparisons. If we ever do move to more generic constant expressions, such code
        // will be needed here.
        if (AstGenFor* const forp = nodep->genforp()) {
            // We should have a GENFOR under here.  We will be replacing the begin,
            // so process here rather than at the generate to avoid iteration problems
            UINFO(9, "  BEGIN " << nodep);
            UINFO(9, "  GENFOR " << forp);
            // Visit child nodes before unrolling
            iterateGenerateCond(forp->initsp());
            iterateGenerateCond(forp->condp());
            iterateGenerateCond(forp->incsp());
            V3Width::widthParamsEdit(forp);  // Param typed widthing will NOT recurse the body
            // Outer wrapper around generate used to hold genvar, and to ensure genvar
            // doesn't conflict in V3LinkDot resolution with other genvars
            // Now though we need to change BEGIN("zzz", GENFOR(...)) to
            // a BEGIN("zzz__BRA__{loop#}__KET__")
            const string beginName = nodep->name();
            // Leave the original Begin, as need a container for the (possible) GENVAR
            // Note m_unroller will replace some AstVarRef's to the loop variable with constants
            // Don't remove any deleted nodes in m_unroller until whole process finishes,
            // as some AstXRefs may still point to old nodes.
            // Unroll after the begin, so the blocks it makes go there, and the begin is no
            // longer special
            m_processor.forgetScopes(forp);
            nodep->addNextHere(forp->unlinkFrBack());
            VL_DO_DANGLING(m_unroller.unroll(forp, beginName), forp);
        } else {
            VL_RESTORER_COPY(m_generateHierName);
            VL_RESTORER(m_genBlockp);
            // An unnamed block that is not a generate scope has no name
            if (!nodep->name().empty()) {
                m_genBlockParents.emplace(nodep, m_genBlockp);
                m_processor.visitScopeItem(nodep, m_genBlockp);
                m_generateHierName += "." + defparamBlockName(nodep->name());
                m_genBlockp = nodep;
            }
            m_genScopes.push_back({nodep, m_generateHierName, {}, {}, false});
            iterateDefParams(nodep->itemsp());
            iterateChildren(nodep);
            m_genScopes.pop_back();
        }
    }
    void visit(AstGenFor* nodep) override {  // LCOV_EXCL_LINE
        nodep->v3fatalSrc("GENFOR should have been wrapped in BEGIN");
    }
    void visit(AstDefParam* nodep) override {
        if (nodep->valueCheck()) {  // Superseded by a later defparam, see V3LinkDot
            UASSERT_OBJ(VN_IS(nodep->rhsp(), NodeExpr), nodep, "Value to check not an expression");
            checkParamNotHierRecurse(nodep->rhsp());
            V3Const::constifyParamsEdit(nodep->rhsp());  // rhsp may change
            if (!VN_IS(nodep->rhsp(), Const)) {
                const AstVarXRef* const targetp = VN_AS(nodep->targetp(), VarXRef);
                const string& dotted = targetp->dotted();
                nodep->v3error("Can't convert defparam value to constant: Param "
                               << targetp->prettyNameQ() << " of "
                               << AstNode::prettyNameQ(dotted.substr(dotted.rfind('.') + 1)));
            }
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        }
        if (nodep->checkTarget()) {  // Its pin has the value; kept for V3LinkDot to check
            // The path from $root, or upwards from the scope of this instance of the module
            const AstVarXRef* const targetp = VN_AS(nodep->targetp(), VarXRef);
            std::deque<string> names = VString::split(targetp->dotted(), '.');
            const bool fromRoot = names.front() == "$root";
            if (fromRoot) names.pop_front();
            string cellPath;
            for (const string& name : names) {
                cellPath = VString::dot(cellPath, ".", defparamBlockName(name));
            }
            const bool anywhere = fromRoot || VN_IS(m_modp, Package);
            m_processor.defparamChecked(nodep, {anywhere ? "" : m_modp->name(),
                                                anywhere ? "" : m_generateHierName, cellPath,
                                                targetp->name()});
            return;
        }
        // The parameters of this instance of the module are known, and the generate blocks
        // above expanded, so nodeDeparam can give the value (IEEE 1800-2023 23.10.1)
        checkParamNotHierRecurse(nodep->rhsp());
        const AstVarXRef* const targetp = VN_AS(nodep->targetp(), VarXRef);
        const string instanceName
            = m_modp->someInstanceName() + m_generateHierName + "." + targetp->dotted();
        const string valuePath = defparamPath(instanceName) + "." + targetp->name();
        m_processor.defparamValue(valuePath, nodep->rhsp()->unlinkFrBack(), nodep->fileline(),
                                  m_modp->someInstanceName());
        m_processor.defparamValueSite(valuePath, nodep->fileline());
        // A path selecting generate loop iterations is checked in each instance
        if (targetp->dotted().find('[') != string::npos) {
            m_processor.defparamInstanceValue(valuePath, nodep->fileline(),
                                              m_modp->someInstanceName());
        }
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }
    void visit(AstGenCase* nodep) override {
        UINFO(9, "  GENCASE " << nodep);
        bool hit = false;
        AstNode* keepp = nullptr;
        iterateGenerateCond(nodep->exprp());
        V3Case::caseLint(nodep);
        // Case-item expressions must also be linked before widthing the case, and their type
        // queries read the instances' declarations, see specializeGenCondTypeQueryRefs
        for (AstGenCaseItem* const itemp : nodep->itemspList()) {
            for (AstNode* const ep : itemp->condspList()) {
                m_processor.resolveDeferredDotsReachableFrom(ep, m_modp);
                specializeGenCondTypeQueryRefs(ep);
            }
        }
        V3Width::widthParamsEdit(nodep);  // Param typed widthing will NOT recurse the
                                          // body, don't trigger errors yet.
        V3Const::constifyParamsEdit(nodep->exprp());  // exprp may change
        const AstConst* const exprp = VN_AS(nodep->exprp(), Const);
        // Constify
        for (AstGenCaseItem* const itemp : nodep->itemspList()) {
            for (AstNode* const ep : itemp->condspList()) {
                iterateGenerateCond(ep);
                VL_DO_DANGLING(V3Const::constifyParamsEdit(ep), ep);  // ep may change
            }
        }
        // Item match
        for (AstGenCaseItem* const itemp : nodep->itemspList()) {
            if (!itemp->isDefault()) {
                for (AstNode* const ep : itemp->condspList()) {
                    if (const AstConst* const ccondp = VN_CAST(ep, Const)) {
                        V3Number match{nodep, 1};
                        match.opCaseEq(ccondp->num(), exprp->num());
                        if (!hit && match.isNeqZero()) {
                            hit = true;
                            keepp = itemp->itemsp();
                        }
                    } else {
                        itemp->v3error("Generate Case item does not evaluate to constant");
                    }
                }
            }
        }
        // Else default match
        for (AstGenCaseItem* const itemp : nodep->itemspList()) {
            if (itemp->isDefault()) {
                if (!hit) {
                    hit = true;
                    keepp = itemp->itemsp();
                }
            }
        }
        // Replace
        if (keepp) {
            keepp->unlinkFrBackWithNext();
            nodep->replaceWith(keepp);
        } else {
            nodep->unlinkFrBack();
        }
        checkDroppedDefparams(nodep);
        // The kept declarations keep their scope, as a generate case is none
        m_processor.forgetScopes(nodep);
        VL_DO_DANGLING(nodep->deleteTree(), nodep);
    }

    void visit(AstNode* nodep) override { iterateChildren(nodep); }

    // A virtual interface type V3Width moved into the type table before this visitor reached it
    // still names the interface definition, which is retired, so make it name the default clone
    void specializeTypeTableIfaceRefs(AstNetlist* netlistp) {
        std::vector<AstIfaceRefDType*> refps;
        netlistp->typeTablep()->foreach([&](AstIfaceRefDType* refp) {
            if (!refp->cellp() && !refp->paramsp() && refp->ifacep()
                && refp->ifacep()->parameterizedTemplate()) {
                refps.push_back(refp);
            }
        });
        if (refps.empty()) return;
        for (AstIfaceRefDType* const refp : refps) {
            AstIface* const clonep = m_processor.ifaceDefaultClone(refp->ifacep());
            refp->ifacep(clonep);
            m_state.m_workQueueNext.emplace(ParamState::WQKey{false, clonep->level()}, clonep);
        }
        processWorkQ();
    }

public:
    const std::vector<ReadInPlace>& readsInPlace() const { return m_readsInPlace; }
    // CONSTRUCTORS
    explicit ParamVisitor(ParamState& state, AstNetlist* netlistp)
        : m_state{state}
        , m_processor{netlistp} {
        m_processor.ifaceSpecializer(ifaceSpecializer());

        // Roots become specializations before their bodies are elaborated.
        m_processor.cloneRoots(netlistp);
        // Relies on modules already being in top-down-order
        iterate(netlistp);
        specializeTypeTableIfaceRefs(netlistp);
        m_processor.checkUnmatchedDefparams();
    }
    ~ParamVisitor() override {
        V3Stats::addStatSum("Param, Statements scanned for references", m_statStmtScans);
        V3Stats::addStat("Param, Generate condition hierarchical references", m_statGenCondRefs);
    }
    ParamProcessor& processor() { return m_processor; }
    VL_UNCOPYABLE(ParamVisitor);
};

//######################################################################
// Process top handler

class ParamTop final : VNDeleter {
    // NODE STATE
    // AstNodeModule::user1 -> bool: already fixed level (temporary)

    // STATE
    ParamState m_state;  // Common state

    // METHODS

    void relinkDots(ParamProcessor& processor) {
        // After an error a Dot may be rejected, or deleted by its replacement when it was in a
        // parameter value, so may not be relinked; compilation aborts after V3Param anyway
        if (V3Error::errorCount()) return;
        // RHSs of AstDots need a relink when LHS is a parameterized class reference
        for (AstDot* const dotp : m_state.m_dots) {
            const AstClassOrPackageRef* const classRefp = VN_AS(dotp->lhsp(), ClassOrPackageRef);
            AstClassOrPackageRef* const rhsp = VN_AS(dotp->rhsp(), ClassOrPackageRef);
            const AstClass* const lhsClassp = VN_AS(classRefp->classOrPackageSkipp(), Class);
            if (AstNode* const itemp = processor.classMember(lhsClassp, rhsp->name())) {
                rhsp->classOrPackageNodep(itemp);
            }
        }
    }

    void fixLevel(AstNodeModule* modp) {
        // Fix up level of module, based on who instantiates it
        if (modp->user1SetOnce()) return;  // Already fixed
        if (m_state.m_parentps[modp].empty()) return;  // Leave top levels alone
        int maxParentLevel = 0;
        for (AstNodeModule* parentp : m_state.m_parentps[modp]) {
            fixLevel(parentp);  // Ensure parent level is correct
            maxParentLevel = std::max(maxParentLevel, parentp->level());
        }
        if (modp->level() <= maxParentLevel) modp->level(maxParentLevel + 1);
        // Not correct fixup of depth(), as it should be mininum.  But depth() is unused
        // past V3LinkParse, so just do something sane in case this code doesn't get updated
        modp->depth(modp->level());
    }

    void resortNetlistModules(AstNetlist* netlistp) {
        // Re-sort module list to be in topological order and fix-up incorrect levels. We need to
        // do this globally at the end due to the presence of recursive modules, which might be
        // expanded in orders that reuse earlier specializations later at a lower level.
        // Gather modules
        std::vector<AstNodeModule*> modps;
        for (AstNodeModule* const modp : netlistp->modulespList()) {
            modp->unlinkFrBack();
            modps.push_back(modp);
        }

        // Fix-up levels
        const VNUser1InUse user1InUse;
        for (AstNodeModule* const modp : modps) fixLevel(modp);

        // Sort by level, retired module templates last
        const auto retired = [](const AstNodeModule* modp) {
            return modp->dead() && modp->parameterizedTemplate();
        };
        std::stable_sort(modps.begin(), modps.end(),
                         [&](const AstNodeModule* ap, const AstNodeModule* bp) {
                             if (retired(ap) != retired(bp)) return retired(bp);
                             return ap->level() < bp->level();
                         });

        // Re-insert modules
        for (AstNodeModule* const modp : modps) netlistp->addModulesp(modp);
    }

    // A type query reading a declaration of a module in place, before the module was specialized,
    // widths its type into the type table, referring to the typedefs of that module. Once only
    // its specializations are instantiated, so it is removed, refer to the typedef or type
    // parameter of the same name of the specialization of the instance the query read through
    // instead. That is the same type, as the query reads in place only a declaration of a type
    // that what the instance overrides cannot change (see m_readsInPlace).
    static void retargetTemplateTypedefRefs(AstNetlist* netlistp, const ParamProcessor& processor,
                                            const std::vector<ParamVisitor::ReadInPlace>& reads) {
        if (reads.empty()) return;
        // The modules instantiated below a top module, as the others are removed (see V3Dead),
        // also one instantiated only in a module that is only specialized
        std::unordered_set<const AstNodeModule*> instantiated;
        std::vector<const AstNodeModule*> todo;
        for (AstNode* nodep = netlistp->modulesp(); nodep; nodep = nodep->nextp()) {
            const AstNodeModule* const modp = VN_AS(nodep, NodeModule);
            if (modp->isTop() && instantiated.emplace(modp).second) todo.push_back(modp);
        }
        while (!todo.empty()) {
            const AstNodeModule* const modp = todo.back();
            todo.pop_back();
            modp->foreach([&](const AstCell* cellp) {
                if (instantiated.emplace(cellp->modp()).second) todo.push_back(cellp->modp());
            });
        }
        // The typedefs and types of each module read that is only specialized
        std::unordered_map<const AstNodeModule*, std::unordered_set<const AstNode*>> templateNodes;
        for (const ParamVisitor::ReadInPlace& read : reads) {
            if (!read.m_modp->parameterizedTemplate() || instantiated.count(read.m_modp)) continue;
            const auto pair
                = templateNodes.emplace(read.m_modp, std::unordered_set<const AstNode*>{});
            if (!pair.second) continue;
            read.m_modp->foreach([&](const AstNode* np) {
                if (VN_IS(np, Typedef) || VN_IS(np, NodeDType)) pair.first->second.emplace(np);
            });
        }
        // The type of each declaration read, in the type table, refers to the specialization of
        // the instance read through
        for (const ParamVisitor::ReadInPlace& read : reads) {
            const auto nodesIt = templateNodes.find(read.m_modp);
            if (nodesIt == templateNodes.end() || !read.m_varp->dtypep()) continue;
            const std::unordered_set<const AstNode*>& nodes = nodesIt->second;
            AstNodeModule* const specp = read.m_cellp->modp();
            read.m_varp->dtypep()->foreach([&](AstRefDType* refp) {
                if (!nodes.count(refp->typedefp()) && !nodes.count(refp->refDTypep())) return;
                // Each instance read through is in a module specialized in turn
                UASSERT_OBJ(specp != read.m_modp && !specp->parameterizedTemplate(), refp,
                            "Type read in place through an instance not specialized");
                retargetRefTo(refp, specp);
            });
        }
        // Through an interface port, it reads the declarations of the interface definition, as
        // only where the instance connects interfaces with their defaults (see ifacesDefault),
        // so refer to the interface's default clone instead
        std::unordered_map<const AstNode*, const AstNodeModule*> ifaceNodes;
        for (const AstNodeModule* const modp : netlistp->modulespList()) {
            if (!VN_IS(modp, Iface) || !modp->parameterizedTemplate()) continue;
            modp->foreach([&](const AstNode* np) {
                if (VN_IS(np, Typedef) || VN_IS(np, NodeDType)) ifaceNodes.emplace(np, modp);
            });
        }
        if (ifaceNodes.empty()) return;
        netlistp->typeTablep()->foreach([&](AstRefDType* refp) {
            auto it = ifaceNodes.find(refp->typedefp());
            if (it == ifaceNodes.end()) it = ifaceNodes.find(refp->refDTypep());
            if (it == ifaceNodes.end()) return;
            if (AstNodeModule* const clonep = processor.findDefaultClone(it->second)) {
                retargetRefTo(refp, clonep);
            }
        });
    }
    // Make 'refp' refer to the typedef or type parameter of its name in 'modp'
    static void retargetRefTo(AstRefDType* refp, AstNodeModule* modp) {
        if (AstTypedef* const typedefp
            = V3LinkDotIfaceCapture::findTypedefInModule(modp, refp->name())) {
            refp->typedefp(typedefp);
            if (AstNodeDType* const subDTypep = typedefp->subDTypep()) {
                refp->refDTypep(subDTypep);
                refp->dtypep(subDTypep);
            }
        } else if (const AstNodeDType* const oldp = refp->refDTypep()) {
            // A type parameter, also one a typedef through an interface port became
            if (AstNodeDType* const dtypep
                = V3LinkDotIfaceCapture::findDTypeInModule(modp, oldp->name(), oldp->type())) {
                refp->refDTypep(dtypep);
                refp->dtypep(dtypep);
            }
        }
    }

public:
    // CONSTRUCTORS
    explicit ParamTop(AstNetlist* netlistp) {
        // Generate if/case folding deletes the losing alternatives, so unlink every reference
        // that may point into one before any is deleted, as may an upwards name of a task.
        // V3LinkDot relinks them after; a reference an instance index reads is relinked once
        // the module's generate blocks are built, see ParamVisitor::visit(AstUnlinkedRef).
        netlistp->foreach([](AstNodeExpr* nodep) {
            if (AstVarXRef* const refp = VN_CAST(nodep, VarXRef)) {
                if (refp->containsGenBlock()) refp->varp(nullptr);
            } else if (AstNodeFTaskRef* const refp = VN_CAST(nodep, NodeFTaskRef)) {
                if (refp->containsGenBlock() || refp->upward()) refp->taskp(nullptr);
            } else if (AstEnumItemRef* const refp = VN_CAST(nodep, EnumItemRef)) {
                if (refp->containsGenBlock()) refp->itemp(nullptr);
            }
        });
        // Relies on modules already being in top-down-order
        ParamVisitor paramVisitor{m_state /*ref*/, netlistp};

        retargetTemplateTypedefRefs(netlistp, paramVisitor.processor(),
                                    paramVisitor.readsInPlace());

        // Mark classes which cannot be removed because they are still referenced
        const ClassRefUnlinkerVisitor classUnlinkerVisitor{netlistp};

        VMemberMap& memberMap = paramVisitor.processor().memberMap();
        netlistp->foreach([&memberMap](AstNodeFTaskRef* ftaskrefp) {
            AstNodeFTask* ftaskp = ftaskrefp->taskp();
            if (!ftaskp || !ftaskp->classMethod()) return;
            // Find the nearest containing (ancestor) class for a node.
            // Uses aboveLoopp() which correctly skips sibling links
            // (e.g. covergroup classes) to find the true parent. A class is a module, so the
            // nearest module is it, if any: stop there, as aboveLoopp() of a module is linear in
            // the number of modules before it.
            const auto ancestorClassOf = [](AstNode* startp) -> AstClass* {
                for (AstNode* np = startp->aboveLoopp(); np; np = np->aboveLoopp()) {
                    if (VN_IS(np, NodeModule)) return VN_CAST(np, Class);
                }
                return nullptr;
            };
            AstClass* refClassp = ancestorClassOf(ftaskrefp);
            if (refClassp == ftaskrefp->classOrPackagep())
                return;  // task is in the same class as reference
            AstClass* classp = ancestorClassOf(ftaskp);
            UASSERT_OBJ(classp, ftaskrefp, "Class method has no class above it");
            // If the FUNCREF and its task are both in the same (clone) class but
            // classOrPackagep still points to the old template, just retarget it
            if (refClassp && refClassp == classp && ftaskrefp->classOrPackagep()
                && ftaskrefp->classOrPackagep() != refClassp) {
                ftaskrefp->classOrPackagep(refClassp);
                return;
            }
            // A call to a class template's method uses its default clone
            if (AstNodeFTask* const newp = defaultCloneMember(memberMap, ftaskp)) {
                ftaskrefp->taskp(newp);
                ftaskrefp->classOrPackagep(VN_AS(newp->aboveLoopp(), Class));
            }
        });

        {
            // Names the scope of a class for each type reference it relinks. A class it adds by
            // specializing a base is not indexed, so is searched for; deletes are deferred.
            const VDTypeNameScopes scopes{netlistp};
            const ParamClassRefDTypeRelinkVisitor paramClassDTypeRelinkVisitor{
                netlistp, paramVisitor.processor()};
        }

        relinkDots(paramVisitor.processor());

        // Retire every definition; only specializations reach later passes.
        paramVisitor.processor().retargetToDefaultClones(netlistp);
        paramVisitor.processor().retireSourceModules(netlistp);

        resortNetlistModules(netlistp);

        // For occasional debug only; this will upset VL_LEAK_CHECKS
        // V3Global::dumpCheckGlobalTree("param-predel", 0, dumpTreeEitherLevel() >= 9);

        // Remove class templates; every use elaborated a specialization.
        // Unlike modules, which we keep around and mark dead() for later V3Dead
        std::unordered_set<AstClass*> removedClassps;
        for (AstClass* const classp : m_state.m_paramClasses) {
            // If there was an error, don't remove classes as they might
            // have remained referenced, and  will crash in V3Broken or
            // other locations. This is fine, we will abort imminently.
            // Mark one with a default clone dead so the clone keeps the name.
            if (V3Error::errorCount()) {
                if (classp->user4p()) classp->dead(true);
                continue;
            }
            removedClassps.emplace(classp);
            VL_DO_DANGLING(pushDeletep(classp->unlinkFrBack()), classp);
        }
        // Remove references to defaulted classes
        // Reuse user3 to mark all nodes being deleted
        AstNode::user3ClearTree();
        for (AstClass* classp : removedClassps) {
            classp->foreach([](AstNode* const nodep) { nodep->user3(true); });
        }
        // Drop stale hierarchical bindings before handing the live design to LinkDot.
        const VNUser1InUse user1InUse;  // In a dead module: 1 a retired template, 2 another
        for (AstNodeModule* const modp : netlistp->modulespList()) {
            if (!modp->dead()) continue;
            const int inDead = modp->parameterizedTemplate() ? 1 : 2;
            modp->foreach([inDead](AstNode* const nodep) { nodep->user1(inDead); });
        }
        // A live reference to a node in a retired template, also in a class nested in one
        const auto needsHierRelink = [](const AstNode* refp, const AstNode* targetp) {
            return targetp && targetp->user1() == 1 && !refp->user1();
        };
        netlistp->foreach([&](AstNode* const nodep) {
            // LinkDot resolves dotted names against the selected instance in the next pass.
            if (AstVarXRef* const refp = VN_CAST(nodep, VarXRef)) {
                if (needsHierRelink(refp, refp->varp())) refp->varp(nullptr);
            } else if (AstNodeFTaskRef* const refp = VN_CAST(nodep, NodeFTaskRef)) {
                if (!refp->dotted().empty() && needsHierRelink(refp, refp->taskp())) {
                    refp->taskp(nullptr);
                    refp->classOrPackagep(nullptr);
                }
            } else if (AstEnumItemRef* const refp = VN_CAST(nodep, EnumItemRef)) {
                if (!refp->dotted().empty() && needsHierRelink(refp, refp->itemp()))
                    refp->itemp(nullptr);
            } else if (AstModportVarRef* const refp = VN_CAST(nodep, ModportVarRef)) {
                if (needsHierRelink(refp, refp->varp())) refp->varp(nullptr);
            }
            nodep->foreachLink([&](AstNode** const linkpp, const char* namep) {
                if (*linkpp && (*linkpp)->user3()) {
                    UINFO(9, "clear   link " << namep << " on " << nodep);
                    *linkpp = nullptr;
                    UINFO(9, "cleared link " << namep << " on " << nodep);
                }
            });
        });
    }
    ~ParamTop() = default;
    VL_UNCOPYABLE(ParamTop);
};

//######################################################################
// Param class functions

void V3Param::param(AstNetlist* rootp) {
    UINFO(2, __FUNCTION__ << ":");
    rootp->clearDeferredParamVarps();  // Defensive: drop any stragglers from a prior invocation

    if (dumpTreeEitherLevel() >= 9) V3LinkDotIfaceCapture::dumpEntries("before V3Param");
    { ParamTop{rootp}; }
    if (dumpTreeEitherLevel() >= 9) V3LinkDotIfaceCapture::dumpEntries("after V3Param");

    V3Global::dumpCheckGlobalTree("param", 0, dumpTreeEitherLevel() >= 3);
}

void V3Param::finalizeDeferredParams(AstNetlist* rootp) {
    // Constify params whose Dot RHS was resolved by V3LinkDot::linkDotParamed.
    for (AstVar* const varp : rootp->deferredParamVarps()) {
        if (varp->valuep() && !VN_IS(varp->valuep(), Const)) V3Const::constifyParamsEdit(varp);
        cleanTwoStateParamValue(varp);
    }
    rootp->clearDeferredParamVarps();
}

void V3Param::checkTemplateIsolation(AstNetlist* rootp) {
    const VNUser1InUse user1InUse;  // Marks nodes owned by original modules
    for (AstNodeModule* const modp : rootp->modulespList()) {
        if (!modp->parameterizedTemplate()) continue;
        modp->foreach([](AstNode* nodep) { nodep->user1(true); });
    }
    const auto checkNode = [](AstNode* nodep) {
        const auto check = [nodep](const AstNode* targetp, const char* field) {
            UASSERT_OBJ(!targetp || !targetp->user1(), nodep,
                        "Live " << field << " points into an original module: " << targetp);
        };
        check(nodep->dtypep(), "dtypep");
        nodep->foreachLink([&](AstNode** linkpp, const char* field) { check(*linkpp, field); });
    };
    UASSERT_OBJ(!rootp->topModulep() || !rootp->topModulep()->user1(), rootp,
                "Original module used as top");
    for (AstNodeModule* const modp : rootp->modulespList()) {
        if (!modp->dead()) modp->foreach(checkNode);
    }
    if (rootp->filesp()) rootp->filesp()->foreachAndNext(checkNode);
    if (rootp->miscsp()) rootp->miscsp()->foreachAndNext(checkNode);
}
