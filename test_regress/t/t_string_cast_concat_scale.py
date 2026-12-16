#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt')

if test.have_dev_gcov:
    test.skip("Too slow with code coverage")

SIZE_RATIO = 4
SIZE_SMALL = 1024
SIZE_LARGE = SIZE_SMALL * SIZE_RATIO
RATIO_MIN = 3
RATIO_MAX = 8  # Linear scaling gives 4x, quadratic gives 16x


def verilation(n):
    # Braces of many packed operands cast to a string, which are checked for array operands
    test.top_filename = f"{test.obj_dir}/t_{n}.v"
    with open(test.top_filename, "w", encoding="utf8") as f:
        f.write(f"module t(input logic [{n - 1}:0] a, output string s);\n")
        f.write("  assign s = string'({" + ", ".join(f"a[{i}]" for i in range(n)) + "});\n")
        f.write("endmodule\n")
    test.lint(verilator_flags2=[
        "--stats", "--debug", "--debugi 0", "--dumpi-tree 0", "--no-debug-check"
    ])
    return test.op_count_read(test.stats)


test.timeout(120)

test.op_count_ok(verilation(SIZE_SMALL), verilation(SIZE_LARGE), RATIO_MIN, RATIO_MAX, r'width')

test.passes()
