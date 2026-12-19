// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Storage a 'ref' argument may share with another variable
//
// Code available from: https://verilator.org
//
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************

#ifndef VERILATOR_V3REFALIAS_H_
#define VERILATOR_V3REFALIAS_H_

#include "config_build.h"
#include "verilatedos.h"

#include <map>
#include <unordered_set>
#include <utility>

class AstNode;
class AstNodeDType;
class AstVar;

//============================================================================

class V3RefAlias final {
    // typeContains results, by (containing type, contained type). Data types are not deleted
    // while this is used, so the keys stay valid.
    std::map<std::pair<const AstNodeDType*, const AstNodeDType*>, bool> m_typeContains;

    bool typeContains(const AstNodeDType* outerp, const AstNodeDType* innerp);
    static bool typeContains(const AstNodeDType* outerp, const AstNodeDType* innerp,
                             std::unordered_set<const AstNodeDType*>& visited);

public:
    // Whether different variables 'ap' and 'bp' may be the same storage, as one or both are
    // 'ref' arguments
    bool mayAlias(const AstVar* ap, const AstVar* bp);
    // Whether 'readp' reads, through a different variable, storage that 'lhsp' writes
    bool readsWritten(const AstNode* readp, const AstNode* lhsp);
};

#endif  // Guard
