// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "verilated.h"
#include "verilated_save.h"
#include "verilated_vpi.h"

#include <memory>

#include VM_PREFIX_INCLUDE

// These require the above. Comment prevents clang-format moving them
#include "TestCheck.h"

int errors = 0;

static void put(int value) {
    const vpiHandle h = vpi_handle_by_name(const_cast<PLI_BYTE8*>("TOP.t.x"), nullptr);
    TEST_CHECK_NZ(h);
    s_vpi_value v;
    v.format = vpiIntVal;
    v.value.integer = value;
    vpi_put_value(h, &v, nullptr, vpiNoDelay);
    vpi_release_handle(h);
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    const char* const filenamep = VL_STRINGIFY(TEST_OBJ_DIR) "/saved.vltsv";
    if (contextp->commandArgsPlusMatch("save")[0]) {
        topp->eval();
        put(7);
        topp->eval();
        TEST_CHECK_EQ(topp->y, 17);
        VerilatedSave os;
        os.open(filenamep);
        os << *topp;
        os.close();
        return errors ? 10 : 0;
    }
    VerilatedRestore is;
    is.open(filenamep);
    is >> *topp;
    is.close();
    // A write before the first evaluation after the restore
    put(32);
    topp->eval();
    TEST_CHECK_EQ(topp->y, 42);
    topp->eval();
    TEST_CHECK_EQ(topp->y, 42);
    put(33);
    topp->eval();
    TEST_CHECK_EQ(topp->y, 43);
    topp->final();
    return errors ? 10 : 0;
}
