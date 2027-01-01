// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Possible targets of calls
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

#ifndef VERILATOR_V3CALLTARGETS_H_
#define VERILATOR_V3CALLTARGETS_H_

#include "config_build.h"
#include "verilatedos.h"

#include "V3Ast.h"

#include <memory>
#include <unordered_map>
#include <vector>

//============================================================================

// The functions an AstNodeCCall may call, including through virtual functions
class V3CallTargets final {
    // MEMBERS
    // Called function -> The functions a dynamically dispatched call of it may resolve to. An
    // empty entry is not computed yet, as it always holds the called function.
    mutable std::unordered_map<const AstCFunc*, std::vector<AstCFunc*>> m_dynamicCalleeps;
    // Called function -> Just itself, for statically dispatched (super) calls
    mutable std::unordered_map<const AstCFunc*, std::vector<AstCFunc*>> m_staticCalleeps;
    // The functions overriding others or overridden, by index, so a walk marks them in a vector
    std::vector<AstCFunc*> m_funcps;  // Index -> Function
    std::unordered_map<const AstCFunc*, uint32_t> m_indices;  // Function -> Index
    // Index -> The indices of the functions directly overriding it, in any derived class
    std::vector<std::vector<uint32_t>> m_overriders;
    // Index -> The indices of the functions a call of it may call, see getDynCallees. Empty if
    // not listed: only for functions called, and those where the walks of several meet.
    mutable std::vector<std::vector<uint32_t>> m_lists;
    mutable std::vector<bool> m_reached;  // Index -> Reached by a walk already
    mutable std::vector<uint32_t> m_walked;  // Index -> Walk of a function called last reaching it
    mutable std::vector<uint32_t> m_walkedPlain;  // Index -> As m_walked, for listedFrom's walks
    mutable uint32_t m_walks = 0;  // Walks made
    mutable size_t m_statListed = 0;  // Overriding functions listed, for complexity
    mutable size_t m_statInspected = 0;  // Overriding functions inspected listing, for complexity

    // CONSTRUCTORS
    V3CallTargets();  // Only made by build()

    // METHODS
    uint32_t indexOf(AstCFunc* cfuncp);  // Index of 'cfuncp', added if new
    const std::vector<AstCFunc*>& getDynCallees(AstCFunc* funcp) const;
    // The list of 'index', walking with 'walked', using the lists of functions reached by other
    // walks if 'reuse'
    void walkFrom(uint32_t index, std::vector<uint32_t>& listed, std::vector<uint32_t>& walked,
                  bool reuse) const;

public:
    // Builds the call targets for the whole netlist, this is the only way to acquire an instance
    static std::unique_ptr<V3CallTargets> build();

    // Returns the AstCFuncs that 'callp' may call, in a deterministic order: 'callp->funcp()'
    // itself first, then, unless it is a super call, which is statically dispatched, the
    // functions overriding it, depth-first.
    const std::vector<AstCFunc*>& getTargets(const AstNodeCCall* callp) const;
    // As above, for a call of 'funcp', a super call if 'superReference'
    const std::vector<AstCFunc*>& getTargets(AstCFunc* funcp, bool superReference) const;
    // Overriding functions listed, and inspected listing them, by this instance, for complexity
    size_t statListed() const { return m_statListed; }
    size_t statInspected() const { return m_statInspected; }
};

#endif  // Guard
