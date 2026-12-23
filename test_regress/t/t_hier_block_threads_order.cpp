// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************

#include <atomic>
#include <chrono>
#include <thread>

static std::atomic<int> s_inside[2];  // Threads evaluating each instance now
static std::atomic<int> s_all{0};  // Threads evaluating any instance now
static std::atomic<int> s_collisions{0};  // Times one evaluated an instance another was in
static std::atomic<int> s_mostAtOnce{0};  // Most threads evaluating instances at once

extern "C" void sub_eval(int id) {
    if (s_inside[id]++) ++s_collisions;
    const int all = ++s_all;
    int most = s_mostAtOnce;
    while (all > most && !s_mostAtOnce.compare_exchange_weak(most, all)) {}
    // Long compared to starting the threads, so a collision that is possible does happen
    std::this_thread::sleep_for(std::chrono::microseconds{200});
    --s_all;
    --s_inside[id];
}

extern "C" int sub_collisions() { return s_collisions; }
extern "C" int sub_most_at_once() { return s_mostAtOnce; }
