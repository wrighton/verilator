// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Check conversion of real to wide stays in the target
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0
//*************************************************************************

#include "verilated.h"

extern "C" int words_overwritten(int width, double value) {
    // Convert into the lower words of a longer vector, and count the changed words above them
    constexpr int WORDS = 12;
    const int targetWords = VL_WORDS_I(width);
    int changed = 0;
    // A written word might equal one pattern, but not both
    for (const EData pattern : {0x00000000U, 0xffffffffU}) {
        VlWide<WORDS> vec;
        for (int i = 0; i < WORDS; ++i) vec[i] = pattern;
        VL_RTOIROUND_W_D(width, vec, value);
        for (int i = targetWords; i < WORDS; ++i) changed += vec[i] != pattern;
    }
    return changed;
}
