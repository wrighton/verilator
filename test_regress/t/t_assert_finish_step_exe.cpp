// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A main program that does not stop on an error in the time step of a $finish, unless asked to

#include VM_PREFIX_INCLUDE

#include <memory>

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};

    while (!contextp->gotFinish()) {
        topp->eval();
        if (!topp->eventsPending()) break;
        contextp->time(topp->nextTimeSlot());
    }
    topp->final();
    VL_PRINTF("gotError=%d errorCount=%d gotFinishError=%d\n", contextp->gotError(),
              contextp->errorCount(), contextp->gotFinishError());
    if (contextp->commandArgsPlusMatch("stop")[0]) contextp->stopOnFinishError();
    VL_PRINTF("End of main\n");
    return 0;
}
