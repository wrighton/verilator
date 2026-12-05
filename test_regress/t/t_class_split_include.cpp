// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// Copyright 2026 by Wilson Snyder. This program is free software; you can
// redistribute it and/or modify it under the terms of either the GNU
// Lesser General Public License Version 3 or the Perl Artistic License
// Version 2.0.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************

#include "verilated.h"
#include "verilated_syms.h"

#include "svdpi.h"

#include <cstring>

// Up to the first 32 bits of the public variable 'namep' of the scope whose name contains 'partp',
// as the scope table of public variables finds it
extern "C" int scope_read(const char* partp, const char* namep) {
    for (const auto& it : *Verilated::scopeNameMap()) {
        if (!std::strstr(it.second->name(), partp)) continue;
        const VerilatedVar* const vp = it.second->varFind(namep);
        if (!vp) return -1;
        // As many bytes as it has, up to a word, read at their width
        if (vp->entSize() == 1) {
            uint8_t value = 0;
            std::memcpy(&value, vp->datap(), sizeof(value));
            return value;
        }
        if (vp->entSize() == 2) {
            uint16_t value = 0;
            std::memcpy(&value, vp->datap(), sizeof(value));
            return value;
        }
        uint32_t value = 0;
        std::memcpy(&value, vp->datap(), sizeof(value));
        return static_cast<int>(value);
    }
    return -2;
}
