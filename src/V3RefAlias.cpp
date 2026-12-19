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
// A 'ref' argument is the variable it is bound to (IEEE 1800-2023 13.5.2), which may be any
// variable of its type, or an element or member of a variable of a type that contains it. A
// 'ref' argument is not bound to a local of its own function, a temporary included. Passes that
// reorder the reads and writes of an assignment use this to keep the reads of such storage
// before the writes, as a blocking assignment evaluates its right-hand side before it writes its
// target (IEEE 1800-2023 10.4.1).
//
// Whether one type may contain another is searched once per pair of types, in time linear in
// the containing type.
//
//*************************************************************************

#include "V3PchAstMT.h"

#include "V3RefAlias.h"

#include <vector>

// Whether a value of type 'innerp' may be part of a value of type 'outerp': an equivalent type, or
// the type of an element or an unpacked structure or union member, at any depth
bool V3RefAlias::typeContains(const AstNodeDType* outerp, const AstNodeDType* innerp) {
    const auto key = std::make_pair(outerp->skipRefp(), innerp->skipRefp());
    const auto it = m_typeContains.find(key);
    if (it != m_typeContains.end()) return it->second;
    std::unordered_set<const AstNodeDType*> visited;  // Types searched, as members may share
    const bool result = typeContains(key.first, key.second, visited);
    m_typeContains.emplace(key, result);
    return result;
}

bool V3RefAlias::typeContains(const AstNodeDType* outerp, const AstNodeDType* innerp,
                              std::unordered_set<const AstNodeDType*>& visited) {
    const AstNodeDType* const dtp = outerp->skipRefp();
    if (!visited.insert(dtp).second) return false;
    // Packed types of the same width may be equivalent (IEEE 1800-2023 6.22.2)
    if (dtp->isIntegralOrPacked()) {
        return innerp->isIntegralOrPacked() && dtp->width() == innerp->width();
    }
    if (dtp->similarDType(innerp)) return true;
    if (const AstNodeUOrStructDType* const structp = VN_CAST(dtp, NodeUOrStructDType)) {
        for (const AstMemberDType* memberp = structp->membersp(); memberp;
             memberp = VN_AS(memberp->nextp(), MemberDType)) {
            if (typeContains(memberp->subDTypep(), innerp, visited)) return true;
        }
        return false;
    }
    return dtp->subDTypep() && typeContains(dtp->subDTypep(), innerp, visited);
}

static bool isRefArg(const AstVar* varp) { return varp->isRef() || varp->isConstRef(); }

bool V3RefAlias::mayAlias(const AstVar* ap, const AstVar* bp) {
    if (ap == bp) return false;
    if (!isRefArg(ap) && !isRefArg(bp)) return false;
    if (!isRefArg(ap) && ap->isFuncLocal()) return false;
    if (!isRefArg(bp) && bp->isFuncLocal()) return false;
    return typeContains(ap->dtypep(), bp->dtypep()) || typeContains(bp->dtypep(), ap->dtypep());
}

// The variable 'nodep' refers to, directly or as a member through a handle, else nullptr
static const AstVar* refVarp(const AstNode* nodep, VAccess& access) {
    if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
        access = refp->access();
        return refp->varp();
    }
    if (const AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) {
        access = refp->access();
        return refp->varp();
    }
    return nullptr;
}

bool V3RefAlias::readsWritten(const AstNode* readp, const AstNode* lhsp) {
    std::vector<const AstVar*> writtenps;  // Variables written
    lhsp->foreach([&](const AstNodeExpr* exprp) {
        VAccess access;
        const AstVar* const varp = refVarp(exprp, access);
        if (varp && access.isWriteOrRW()) writtenps.push_back(varp);
    });
    if (writtenps.empty()) return false;
    return readp->exists([&](const AstNodeExpr* exprp) {
        VAccess access;
        const AstVar* const varp = refVarp(exprp, access);
        if (!varp || !access.isReadOrRW()) return false;
        for (const AstVar* const writtenp : writtenps) {
            if (mayAlias(writtenp, varp)) return true;
        }
        return false;
    });
}
