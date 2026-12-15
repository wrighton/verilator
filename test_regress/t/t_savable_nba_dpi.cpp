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

static std::string path(const char* namep) {
    return std::string{VL_STRINGIFY(TEST_OBJ_DIR) "/"} + namep;
}
static void save(VM_PREFIX& top, const char* namep) {
    VerilatedSave os;
    os.open(path(namep).c_str());
    os << top;
}

static void evalCb(void* datap) { static_cast<VM_PREFIX*>(datap)->eval(); }

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    VM_PREFIX top{contextp.get(), "top0"};
    top.clk = 0;
    top.eval();
    svSetScope(svGetScopeFromName("top0.t"));
    for (int i = 0; i < 4; ++i) set_data(i, i + 1);
    top.eval();
    // Clock edges, each committing the updates of the loop through its own queue
    for (int edge = 0; edge < 4; ++edge) {
        top.clk = 1;
        top.eval();
        top.clk = 0;
        top.eval();
    }
    if (top.o != 3) vl_fatal(__FILE__, __LINE__, "", "Loop updates not made");
    // Nothing pending: no warning
    save(top, "idle.vltsv");
    // Two updates pending: a warning for each save
    set_data(1, 5);
    set_data(2, 37);
    save(top, "pending_again.vltsv");
    // A warning's flush callbacks may evaluate the model, but not before it is saved
    Verilated::addFlushCb(evalCb, &top);
    save(top, "pending.vltsv");
    Verilated::removeFlushCb(evalCb, &top);
    // Still pending in the model saved, so made at its next evaluation
    top.eval();
    if (get_data(1) != 5 || get_data(2) != 37) {
        vl_fatal(__FILE__, __LINE__, "", "Pending update lost");
    }
    // Not in the checkpoint, so a model restored from it never makes it
    {
        VM_PREFIX restored{contextp.get(), "restored"};
        VerilatedRestore is;
        is.open(path("pending.vltsv").c_str());
        is >> restored;
        is.close();
        restored.eval();
        svSetScope(svGetScopeFromName("restored.t"));
        if (get_data(1) != 2 || get_data(2) != 3) {
            vl_fatal(__FILE__, __LINE__, "", "Update restored");
        }
    }
    VL_PRINTF("*-* All Finished *-*\n");
    return 0;
}
