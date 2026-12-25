// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0
//
//*************************************************************************

#include "svdpi.h"

#include "Vt_nonstd_accepted__Dpi.h"

void dpii_ref(int* x, int y) { *x = *x * 10 + y; }

int dpii_open(const svOpenArrayHandle i, const svOpenArrayHandle o) {
    *static_cast<int*>(svGetArrayPtr(o)) = *static_cast<int*>(svGetArrayPtr(i)) + 1;
    return svDimensions(i) + svDimensions(o);
}
