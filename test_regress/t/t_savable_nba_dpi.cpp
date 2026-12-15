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
#include "verilated_save.h"

#include "svdpi.h"

#include VM_PREFIX_INCLUDE
#include "Vt_savable_nba_dpi__Dpi.h"

#include <memory>
#include <string>

static void save(VM_PREFIX& top, const char* namep) {
    VerilatedSave os;
    os.open((std::string{VL_STRINGIFY(TEST_OBJ_DIR) "/"} + namep).c_str());
    os << top;
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    VM_PREFIX top{contextp.get()};
    top.eval();
    svSetScope(svGetScopeFromName("TOP.t"));
    // Nothing pending: no warning
    save(top, "idle.vltsv");
    VL_PRINTF("-Info: saved idle\n");
    // One assignment pending: warned once
    set_data(2, 37);
    save(top, "pending.vltsv");
    // Still pending in the model saved, so made at its next evaluation
    top.eval();
    if (get_data(2) != 37) vl_fatal(__FILE__, __LINE__, "", "Pending assignment lost");
    VL_PRINTF("*-* All Finished *-*\n");
    return 0;
}
