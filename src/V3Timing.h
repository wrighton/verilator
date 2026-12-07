// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Prepare AST for features features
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

#ifndef _V3TIMING_H_
#define _V3TIMING_H_

#include "config_build.h"
#include "verilatedos.h"

#include "V3Ast.h"

//============================================================================

class V3Timing final {
public:
    static void timingAll(AstNetlist* nodep) VL_MT_DISABLED;
    // Choose whether std::mailbox waits on its wait queues, while calls tell if they are pure
    static void chooseMailboxWaits(AstNetlist* nodep) VL_MT_DISABLED;
    // Whether evaluating the model may reach a use of the delay scheduler
    static bool delaysReachable(AstNetlist* nodep) VL_MT_DISABLED;
    // Whether the intra-assignment timing control of 'nodep', in an 'always' sensitive to edges
    // only, leaves that process static: a constant delay, the assignment not from an inlined task,
    // and its process not split, which would run the parts in the order of their scheduling
    // regions, rather than as written, around what the assignment evaluates when it executes
    static bool delayedNbaKeepsStatic(const AstAssignDly* nodep) VL_MT_DISABLED;
    // Scale a delay in the given time unit to time precision ticks, rounding real delays; #1step
    // is one tick. With 'ticksPerUnitp', an integral delay is left for the caller to scale by it.
    static AstNodeExpr* delayToTicks(AstNodeExpr* valuep, VTimescale timeunit,
                                     uint64_t* ticksPerUnitp = nullptr) VL_MT_DISABLED;
    // Move timing control 'controlp' of 'nodep' (intra-assignment, or of '->>') to a statement
    // holding 'nodep' after it; return that statement, or nullptr if there is no timing control
    static AstNodeStmt* factorOutTimingControl(AstNodeStmt* nodep,
                                               AstNode* controlp) VL_MT_DISABLED;
};

#endif  // Guard
