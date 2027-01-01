// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Inlining of modules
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

#ifndef VERILATOR_V3TASK_H_
#define VERILATOR_V3TASK_H_

#include "config_build.h"
#include "verilatedos.h"

#include "V3Ast.h"
#include "V3Container.h"
#include "V3Error.h"

#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

//============================================================================

using V3TaskConnect = std::pair<AstVar*, AstArg*>;  // [port, pin-connects-to]
using V3TaskConnects = std::vector<V3TaskConnect>;  // [ [port, pin-connects-to] ... ]

class V3TaskConnectState final {
    VNDeleter m_deleter;  // Allow delayed deletion of nodes
    bool m_didWrap = false;  // Made a wrapper
    using WrapMap = std::map<std::pair<AstNodeFTask*, std::string>, AstNodeFTask*>;
    WrapMap m_wrapMap;  // Map of {old function, arguments} -> new function
    // Output and inout arguments whose default, as written, is not an lvalue
    std::unordered_set<const AstVar*> m_nonLValueDefaults;
    // Output and inout arguments whose default, as written, is a select, a member or a
    // concatenation -> its width
    std::unordered_map<const AstVar*, int> m_selectDefaults;
    const char* m_omitContextp = nullptr;  // Where the call connected may not write arguments

public:
    V3TaskConnectState() = default;
    ~V3TaskConnectState() = default;
    void pushDeletep(AstNode* nodep) { m_deleter.pushDeletep(nodep); }
    bool didWrap() const { return m_didWrap; }
    void setDidWrap() { m_didWrap = true; }
    WrapMap& wrapMap() { return m_wrapMap; }
    void nonLValueDefault(const AstVar* portp) { m_nonLValueDefaults.emplace(portp); }
    bool isNonLValueDefault(const AstVar* portp) const { return m_nonLValueDefaults.count(portp); }
    void selectDefault(const AstVar* portp, int width) { m_selectDefaults.emplace(portp, width); }
    const char* omitContextp() const { return m_omitContextp; }
    void omitContextp(const char* contextp) { m_omitContextp = contextp; }
    // Width of the default of 'portp' as written if a select, a member or a concatenation, else 0
    int selectDefaultWidth(const AstVar* portp) const {
        const auto it = m_selectDefaults.find(portp);
        return it == m_selectDefaults.end() ? 0 : it->second;
    }
};

//============================================================================

class V3Task final {
    static const char* const s_dpiTemporaryVarSuffix;

public:
    static void taskAll(AstNetlist* nodep) VL_MT_DISABLED;
    /// Return vector of [port, pin-connects-to]  (SLOW)
    static V3TaskConnects taskConnects(AstNodeFTaskRef* nodep, AstNode* taskDeclsp,
                                       V3TaskConnectState* statep = nullptr,
                                       bool makeChanges = true) VL_MT_DISABLED;
    static V3TaskConnects taskConnects(AstSchemaRef* nodep,
                                       bool makeChanges = true) VL_MT_DISABLED;
    static V3TaskConnects taskConnects(AstRSProdItem* nodep) VL_MT_DISABLED;
    static void taskConnectWrap(AstNodeFTaskRef* nodep, const V3TaskConnects& tconnects,
                                V3TaskConnectState* statep,
                                const VInsertionSet<const AstVar*>& argWrap) VL_MT_DISABLED;
    static AstNodeFTask* taskConnectWrapNew(AstNodeFTask* taskp, const string& newname,
                                            const V3TaskConnects& tconnects,
                                            const VInsertionSet<const AstVar*>& argWrap,
                                            const V3TaskConnectState& state) VL_MT_DISABLED;
    static string assignInternalToDpi(AstVar* portp, bool isPtr, const string& frSuffix,
                                      const string& toSuffix,
                                      const string& frPrefix = "") VL_MT_DISABLED;
    static string assignDpiToInternal(const string& lhsName, AstVar* rhsp) VL_MT_DISABLED;
    static const char* dpiTemporaryVarSuffix() VL_MT_SAFE { return s_dpiTemporaryVarSuffix; }
};

#endif  // Guard
