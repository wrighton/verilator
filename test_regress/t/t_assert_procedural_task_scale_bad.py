#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

# A procedure calling a ring of tasks, each calling the next twice, of which one blocks, so no
# clock is inferred (IEEE 1800-2023 16.14.6 a)); found once per task, in bounded time

import vltest_bootstrap

test.scenarios('vlt')

test.top_filename = f"{test.obj_dir}/t_assert_procedural_task_scale_bad.v"

RINGS = (64, 256)

with open(test.top_filename, "w", encoding="utf8") as f:
    f.write("module t (input clk, input a, input b, input int depth);\n")
    for size in RINGS:
        for i in range(size):
            nxt = f"ring{size}_{(i + 1) % size}"
            f.write(f"  task automatic ring{size}_{i}(int n);\n")
            f.write(f"    if (n > 0) begin\n      {nxt}(n - 1);\n      {nxt}(n - 2);\n    end\n")
            if i == 0:
                f.write("    #1;\n")
            f.write("  endtask\n")
        f.write(f"  always @(posedge clk) begin\n    ring{size}_0(depth);\n")
        f.write("    assert property (a |-> ##1 b);\n  end\n")
    f.write("endmodule\n")

test.timeout(30)

test.lint(verilator_flags2=['--assert', '--timing'], fails=True)

test.file_grep(
    test.compile_log_filename,
    r'%Error: .*t_assert_procedural_task_scale_bad.v:389:5: Concurrent assertion has no clock')
test.file_grep(
    test.compile_log_filename,
    r'%Error: .*t_assert_procedural_task_scale_bad.v:1930:5: Concurrent assertion has no clock')

test.passes()
