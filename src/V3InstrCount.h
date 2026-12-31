// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Estimate instruction count to run the logic
//                         we would generate for any given AST subtree.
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

#ifndef VERILATOR_V3INSTRCOUNT_H_
#define VERILATOR_V3INSTRCOUNT_H_

#include "config_build.h"
#include "verilatedos.h"

class AstNode;

class V3InstrCount final {
public:
    // Return the estimate count of instructions we'd incur while running
    // code in and under nodep.
    //
    // This is a rough estimate; we don't know what path we'll take through
    // conditionals in nodep, so we assume we take the longest path.
    //
    // If nodep is an AstActive, returns 0.
    // If nodep contains nested AstActives, raises an error.
    //
    // If assertNoDups is true, marks user1 on each AstNode scanned.  Then
    // if we see the same node twice (across more than one call to count,
    // potentially) raises an error.
    // Optional osp is stream to dump critical path to.
    //
    // Also predicts each AstIf without a prediction yet, see V3Branch.
    static uint64_t count(AstNode* nodep, bool assertNoDups,
                          std::ostream* osp = nullptr) VL_MT_DISABLED;

    // Largest count; larger sums, such as huge profile_data -hier-dpi costs, saturate. MTask
    // scheduling sums and scales costs in 64 bits; this keeps that arithmetic in range unless
    // around 10^5 capped counts fall on one critical path.
    static constexpr uint64_t MAX_COUNT = 1ULL << 40;
    // Sum of two instruction counts, saturating at MAX_COUNT
    static uint64_t addCounts(uint64_t a, uint64_t b) VL_PURE {
        return (a >= MAX_COUNT || b >= MAX_COUNT - a) ? MAX_COUNT : a + b;
    }
    // Instruction count times a number of iterations, saturating at MAX_COUNT
    static uint64_t mulCounts(uint64_t count, uint64_t iterations) VL_PURE {
        return iterations && count > MAX_COUNT / iterations ? MAX_COUNT : count * iterations;
    }
};

#endif  // guard
