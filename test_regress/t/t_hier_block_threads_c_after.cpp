// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

#include <atomic>

static std::atomic<int> s_values[100];

extern "C" void c_set(int id, int value) { s_values[id] = value; }
extern "C" int c_get(int id) { return s_values[id]; }
