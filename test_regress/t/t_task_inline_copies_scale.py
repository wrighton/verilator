#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

# Tasks calling each other in a long cycle, and a long chain of tasks each calling the next
# twice, are not inlined into copies exponential in their number, also for a cycle of tasks of
# a package called from a class, and a cycle of tasks with wide variables

import vltest_bootstrap

test.scenarios('vlt')

test.top_filename = f"{test.obj_dir}/{test.name}.v"

SIZE = 16


def task(name, called, waits, wide=False):
    text = f"  task automatic {name}(input int n, output int r);\n    int r1, r2;\n"
    if wide:
        text += ("    logic [64:0] w65;\n    logic [254:0] w255;\n    w65 = {1'b1, 64'(n)};\n"
                 "    w255 = {w65, 190'(n)};\n")
    text += "    r = n;\n"
    if called:
        text += (f"    if (n > 0) begin\n      {called}(n - 1, r1);\n      {called}(n - 2, r2);\n"
                 "      r = r1 + r2 + 1;\n    end\n")
    if waits:
        text += "    #1;\n"
    return text + "  endtask\n"


with open(test.top_filename, "w", encoding="utf8") as f:
    f.write("package p;\n")
    for i in range(SIZE):
        f.write(task(f"pring{i}", f"pring{(i + 1) % SIZE}", False))
    f.write("endpackage\n")
    f.write("class C;\n  task run(input int n, output int r);\n    p::pring0(n, r);\n    #1;\n"
            "  endtask\nendclass\n")
    f.write("module t (input bit clk, input int depth, output int out1, output int out2,\n"
            "          output int out3, output int out4);\n")
    for i in range(SIZE):
        f.write(task(f"ring{i}", f"ring{(i + 1) % SIZE}", i == 0))
        f.write(task(f"chain{i}", f"chain{i + 1}" if i + 1 < SIZE else "", False))
        f.write(task(f"wring{i}", f"wring{(i + 1) % SIZE}", i == 0, True))
    f.write("  C c = new;\n")
    f.write("  always @(posedge clk) begin\n    int r1, r2, r3, r4;\n    ring0(depth, r1);\n")
    f.write("    chain0(depth, r2);\n    wring0(depth, r3);\n    c.run(depth, r4);\n")
    f.write("    out1 <= r1;\n    out2 <= r2;\n    out3 <= r3;\n    out4 <= r4;\n  end\n"
            "endmodule\n")

test.lint(verilator_flags2=['--timing', '--stats'])

# Four tasks of the cycles and of the chain are called as functions rather than copied
test.file_grep(test.stats, r'Optimizations, Functions not inlined as too large to copy\s+(\d+)', 4)

# Code linear in the number of tasks: the assignments of the PreOrder stage, the second column
assigns = test.file_grep(test.stats, r'Node count, ASSIGN +\d+ +(\d+)')
if assigns and int(assigns[0]) > 400 * 4 * SIZE:
    test.error(f"Too many assignments: {assigns[0]}")

test.passes()
