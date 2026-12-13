// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include <verilated.h>

#include <cstdio>
#include <memory>
#include <thread>

#include VM_PREFIX_INCLUDE

static void sim(VerilatedContext* contextp, VM_PREFIX* topp) {
    // $finish ends the context of the thread
    Verilated::threadContextp(contextp);
    while (!contextp->gotFinish()) {
        topp->eval();
        contextp->timeInc(1);
    }
    topp->final();
}

int main(int argc, char** argv) {
    // Two contexts run from one thread, interleaved, each warn once
    {
        const std::unique_ptr<VerilatedContext> c0{new VerilatedContext};
        const std::unique_ptr<VerilatedContext> c1{new VerilatedContext};
        const std::unique_ptr<VM_PREFIX> t0{new VM_PREFIX{c0.get(), "t0"}};
        const std::unique_ptr<VM_PREFIX> t1{new VM_PREFIX{c1.get(), "t1"}};
        while (!c0->gotFinish() || !c1->gotFinish()) {
            // $finish ends the context of the thread
            Verilated::threadContextp(c0.get());
            if (!c0->gotFinish()) t0->eval();
            Verilated::threadContextp(c1.get());
            if (!c1->gotFinish()) t1->eval();
            c0->timeInc(1);
            c1->timeInc(1);
        }
        t0->final();
        t1->final();
    }
    // Two contexts run concurrently, each warn once
    {
        const std::unique_ptr<VerilatedContext> c0{new VerilatedContext};
        const std::unique_ptr<VerilatedContext> c1{new VerilatedContext};
        const std::unique_ptr<VM_PREFIX> t0{new VM_PREFIX{c0.get(), "t0"}};
        const std::unique_ptr<VM_PREFIX> t1{new VM_PREFIX{c1.get(), "t1"}};
        std::thread thread0{sim, c0.get(), t0.get()};
        std::thread thread1{sim, c1.get(), t1.get()};
        thread0.join();
        thread1.join();
    }
    // Two models in one context, each warn once
    {
        const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
        const std::unique_ptr<VM_PREFIX> t0{new VM_PREFIX{contextp.get(), "t0"}};
        const std::unique_ptr<VM_PREFIX> t1{new VM_PREFIX{contextp.get(), "t1"}};
        t0->eval();
        t1->eval();
        t0->final();
        t1->final();
    }
    std::printf("*-* All Finished *-*\n");
    return 0;
}
