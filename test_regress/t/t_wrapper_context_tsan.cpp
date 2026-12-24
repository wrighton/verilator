// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include <verilated.h>

#include <memory>
#include <thread>

#include VM_PREFIX_INCLUDE

// Each thread constructs, evaluates and destroys its own context and model, as one model's
// construction and evaluation must be on the same thread; so the two threads share only the
// attachment of their contexts, unordered between them
static void sim() {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get(), "top"}};
    while (!contextp->gotFinish()) {
        topp->clk = !topp->clk;
        topp->eval();
        contextp->timeInc(1);
    }
    topp->final();
}

// One thread reads the flags of a context while another sets them
static void flags() {
    VerilatedContext context;
    std::thread reader{[&context] {
        while (!context.errorCount() || !context.gotError() || !context.gotFinish()) {
            std::this_thread::yield();
        }
    }};
    context.errorCountInc();
    context.gotError(true);
    context.gotFinish(true);
    reader.join();
}

int main() {
    std::thread t0{sim};
    std::thread t1{sim};
    t0.join();
    t1.join();
    flags();
    return 0;
}
