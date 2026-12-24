// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "svdpi.h"

#include <cstdarg>
#include <cstdio>

extern "C" void sv_note();

static svScope s_scope = nullptr;  // Scope of the notes, null if off
static bool s_inNote = false;  // Printing a note

extern "C" void notes(svBit on) { s_scope = on ? svGetScope() : nullptr; }

int user_printf(const char* formatp, ...) {
    // Print a note with $display before each text, while its caller waits
    if (s_scope && !s_inNote) {
        s_inNote = true;
        svSetScope(s_scope);
        sv_note();
        s_inNote = false;
    }
    va_list ap;
    va_start(ap, formatp);
    const int result = std::vprintf(formatp, ap);
    va_end(ap);
    return result;
}
