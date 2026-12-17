// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0
//
//*************************************************************************

#include "svdpi.h"

#include <cstdio>

extern "C" int get_marker();

// Check, through a DPI export, what the code after the #0 wrote
extern "C" void report() {
    const int marker = get_marker();
    if (marker != 3) {
        printf("%%Error: got=%d exp=3\n", marker);
    } else {
        printf("*-* All Finished *-*\n");
    }
}
