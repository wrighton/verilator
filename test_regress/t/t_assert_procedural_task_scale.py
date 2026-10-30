#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

# Whether a procedure calls a task that blocks, which prevents inferring its clock (IEEE
# 1800-2023 16.14.6), is found once per task, also for tasks that all call each other, and
# through a long chain of calls

import vltest_bootstrap

test.scenarios('vlt')

test.top_filename = f"{test.obj_dir}/t_assert_procedural_task_scale.v"

CLIQUES = (16, 32)  # Tasks each calling all the others of their clique
CHAIN = 512  # Tasks each calling the next

with open(test.top_filename, "w", encoding="utf8") as f:
    f.write("module t (input clk, input a, input b);\n")
    for size in CLIQUES:
        for i in range(size):
            f.write(f"  task automatic clique{size}_{i}(int n);\n")
            for j in range(size):
                if j != i:
                    f.write(f"    if (n > {j}) clique{size}_{j}(n - 1);\n")
            f.write("  endtask\n")
        for _ in range(2):
            f.write(f"  always @(posedge clk) begin\n    clique{size}_0(3);\n")
            f.write("    assert property (a |=> b);\n  end\n")
    for i in range(CHAIN):
        f.write(f"  task automatic chain_{i}(int n);\n")
        if i + 1 < CHAIN:
            f.write(f"    chain_{i + 1}(n);\n")
        f.write("  endtask\n")
    f.write("  always @(posedge clk) begin\n    chain_0(0);\n")
    f.write("    assert property (a |=> b);\n  end\n")
    f.write("endmodule\n")

test.timeout(60)

test.lint(verilator_flags2=['--assert', '--timing', '--stats'])

# Each task body is walked once, and pushed on and popped off the analysis stack once
TASKS = sum(CLIQUES) + CHAIN
test.file_grep(test.stats, r'Assertions, NFA procedure task walks\s+(\d+)', TASKS)
test.file_grep(test.stats, r'Assertions, NFA procedure task stack operations\s+(\d+)', 2 * TASKS)
test.file_grep(test.stats, r'Assertions, Pre procedure task walks\s+(\d+)', TASKS)
test.file_grep(test.stats, r'Assertions, Pre procedure task stack operations\s+(\d+)', 2 * TASKS)

test.passes()
