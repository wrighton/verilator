// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Moving an associative array variable with a large default moves its defaults, copying none of
// their elements

#include "verilated.h"

#include <memory>

#include VM_PREFIX_INCLUDE

static int s_copies = 0;  // Copies of Counted

struct Counted final {
    int m_value = 0;
    Counted() = default;
    Counted(const Counted& rhs)
        : m_value{rhs.m_value} {
        ++s_copies;
    }
    Counted& operator=(const Counted& rhs) {
        m_value = rhs.m_value;
        ++s_copies;
        return *this;
    }
    Counted(Counted&&) = default;
    Counted& operator=(Counted&&) = default;
    ~Counted() = default;
};

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    for (const size_t size : {128, 1024, 8192}) {
        // A default given by a literal, a queue of a variable
        VlQueue<Counted> defaultq;
        defaultq.atDefaultInit();
        for (size_t i = 0; i < size; ++i) defaultq.push_back(Counted{});
        VlAssocArray<int, VlQueue<Counted>> fromp{defaultq, {}};
        fromp.atDefaultInit().atDefaultInit();
        fromp.atWrite(1).push_back(Counted{});
        VlAssocArray<int, VlQueue<Counted>> top;
        top.atDefaultInit().atDefaultInit();
        s_copies = 0;
        top = std::move(fromp);
        if (s_copies != 0) {
            VL_PRINTF("%%Error: moving with a default of %zu elements copied %d\n", size,
                      s_copies);
            return 1;
        }
        if (top.atDefault().size() != size || top.at(1).size() != size + 1) {
            VL_PRINTF("%%Error: moved array of %zu elements wrong\n", size);
            return 1;
        }
    }
    for (const size_t size : {16, 64, 256, 1024}) {
        // A default that is a queue of queues, which already has a variable's default: its
        // elements are not visited again. Those built here before it was set would take it.
        VlQueue<VlQueue<Counted>> defaultq;
        for (size_t i = 0; i < size; ++i) defaultq.push_back(VlQueue<Counted>{});
        defaultq.atDefaultInit().atDefaultInit();
        VlAssocArray<int, VlQueue<VlQueue<Counted>>> fromp{defaultq, {}};
        fromp.atDefaultInit().atDefaultInit().atDefaultInit();
        VlAssocArray<int, VlQueue<VlQueue<Counted>>> top;
        top.atDefaultInit().atDefaultInit().atDefaultInit();
        s_copies = 0;
        top = std::move(fromp);
        if (s_copies != 0) {
            VL_PRINTF("%%Error: moving with a default of %zu queues visited them\n", size);
            return 1;
        }
    }
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    topp->eval();
    topp->final();
    VL_PRINTF("*-* All Finished *-*\n");
    return 0;
}
