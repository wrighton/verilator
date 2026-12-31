// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include VM_PREFIX_INCLUDE

#include <memory>

// These require the above. Comment prevents clang-format moving them
#include "TestCheck.h"

int errors = 0;

double sc_time_stamp() { return 0; }

int main(int argc, char** argv) {
    const std::unique_ptr<VM_PREFIX> tb{new VM_PREFIX{"tb"}};
    for (int value = 0; value < 4; ++value) {
        tb->B = value & 1;
        tb->C = (value >> 1) & 1;
        tb->eval();
        TEST_CHECK_EQ(tb->U, tb->B);
        TEST_CHECK_EQ(tb->V, tb->C);
    }
    tb->final();
    if (!errors) printf("*-* All Finished *-*\n");
    return errors ? 10 : 0;
}
