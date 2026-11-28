#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

# Tasks calling each other in a long cycle, and a long chain of tasks each calling the next
# twice, compile in bounded time, as inlining them would copy them exponentially

import vltest_bootstrap

test.scenarios('vlt')

test.top_filename = f"{test.obj_dir}/t_task_inline_copies_scale.v"

SIZE = 64


def task(name, called, waits):
    text = f"  task automatic {name}(input int n, output int r);\n    int r1, r2;\n    r = n;\n"
    if called:
        text += (f"    if (n > 0) begin\n      {called}(n - 1, r1);\n      {called}(n - 2, r2);\n"
                 "      r = r1 + r2 + 1;\n    end\n")
    if waits:
        text += "    #1;\n"
    return text + "  endtask\n"


with open(test.top_filename, "w", encoding="utf8") as f:
    f.write("module t (input bit clk, input int depth, output int out1, output int out2);\n")
    for i in range(SIZE):
        f.write(task(f"ring{i}", f"ring{(i + 1) % SIZE}", i == 0))
        f.write(task(f"chain{i}", f"chain{i + 1}" if i + 1 < SIZE else "", False))
    f.write("  always @(posedge clk) begin\n    int r1, r2;\n    ring0(depth, r1);\n")
    f.write("    chain0(depth, r2);\n    out1 <= r1;\n    out2 <= r2;\n  end\nendmodule\n")

test.timeout(30)

test.lint(verilator_flags2=['--timing', '--stats'])

# Tasks of the cycle and of the chain, each too large once the calls in it are inlined
test.file_grep(test.stats, r'Optimizations, Functions not inlined as too large to copy\s+(\d+)',
               14)

test.passes()
