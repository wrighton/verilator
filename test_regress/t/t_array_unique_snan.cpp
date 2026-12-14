// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include <cfenv>

// The invalid operation exception, which a comparison of a signaling NaN raises
extern "C" void clear_invalid() { std::feclearexcept(FE_INVALID); }
extern "C" int raised_invalid() { return std::fetestexcept(FE_INVALID) != 0; }
// Whether the exception is raised, read and cleared as the checks need
extern "C" int invalid_observable() {
    if (std::feclearexcept(FE_INVALID) != 0) return 0;
    if (std::feraiseexcept(FE_INVALID) != 0) return 0;
    if (std::fetestexcept(FE_INVALID) == 0) return 0;
    if (std::feclearexcept(FE_INVALID) != 0) return 0;
    return std::fetestexcept(FE_INVALID) == 0;
}
// The bits of signaling NaNs, given at run time so not folded
extern "C" unsigned long long snan_bits(int which) {
    return which == 1 ? 0x7ff0000000000001ULL : 0xfff0000000000002ULL;
}
