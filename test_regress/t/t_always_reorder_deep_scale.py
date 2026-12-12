#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import re

import vltest_bootstrap

test.scenarios('vlt')

# Reordering an always block of many branches nested in lists n / 4 deep scales linearly, see also
# t_always_reorder_scale
SIZE_RATIO = 4
SIZE_SMALL = 512
SIZE_LARGE = SIZE_SMALL * SIZE_RATIO
RATIO_MIN = 3
RATIO_MAX = 8  # Linear scaling gives 4x, quadratic gives 16x
# Deeply nested lists make other passes slow, so all but the shape with outputs are smaller
DEEP_SMALL = SIZE_SMALL // 2
DEEP_LARGE = SIZE_LARGE // 2


def compile_counted(ignored, crossed):
    # Without splitting, so each block is reordered whole; and without rerolling assignments into
    # loops, which is slow on deeply nested lists
    test.compile(verilator_flags2=[
        "--stats", "-fno-split", "-fno-reloop", "--debug", "--debugi 0", "--dumpi-tree 0",
        "--no-debug-check"
    ],
                 make_main=False,
                 verilator_make_gmake=False)
    # Read anew, as test.file_contents() keeps the contents of the first compile
    with open(test.stats, 'r', encoding="utf8") as fh:
        stats = fh.read()
    got = re.search(r'Optimizations, Reorder, edges into writers ahead of readers\s+(\d+)', stats)
    if not got or int(got.group(1)) != ignored:
        test.error(f"Expected {ignored} edges into writers ahead of readers in " + test.stats)
    got = re.search(r'Optimizations, Reorder, edges across colors in cycles\s+(\d+)', stats)
    if not got or int(got.group(1)) != crossed:
        test.error(f"Expected {crossed} edges across colors in cycles in " + test.stats)
    return test.op_count_read(test.stats)


def deep_verilation(n, level, branch, expect, others=()):
    # Lists nested n / 4 deep, each holding the level statement ahead of the next list, around n
    # branches; 'expect' gives the counts of compile_counted
    test.top_filename = f"{test.obj_dir}/t_deep_{n}.v"
    with open(test.top_filename, "w", encoding="utf8") as f:
        f.write("module t(input logic clk, input logic [62:0] in, output logic [62:0] out);\n")
        f.write("  logic [62:0] y;\n")
        f.write("  logic [62:0] z;\n")
        f.write("  logic [62:0] q;\n")
        for line in others:
            f.write(f"  {line}\n")
        f.write("  always_ff @(posedge clk) begin\n")
        for i in range(n // 4):
            f.write(f"    {level(i)}\n")
            f.write(f"    if (in[{i % 63}]) begin\n")
        for i in range(n):
            f.write(f"    if (in[{(i + 7) % 63}]) begin\n")
            for stmt in branch(i):
                f.write(f"      {stmt}\n")
            f.write("    end\n")
        for i in range(n // 4):
            f.write("    end\n")
        f.write("  end\n")
        f.write("  assign out = y ^ z ^ q;\n")
        f.write("endmodule\n")
    return compile_counted(*expect)


def alternating_branch(i):
    # Nonblocking assignments reading each other's variables
    return [f"y <= (z << 3) ^ in ^ 63'({i});", f"z <= (y << 1) + in + 63'({i});"]


test.timeout(120)

# Each branch but the last, and each list writing q but the innermost, comes ahead of a read; two
# counted in each branch of alternating assignments
test.op_count_ok(
    deep_verilation(DEEP_SMALL, lambda i: f"q <= q + 63'({i});", alternating_branch,
                    (2 * DEEP_SMALL + DEEP_SMALL // 4 - 3, 2 * DEEP_SMALL)),
    deep_verilation(DEEP_LARGE, lambda i: f"q <= q + 63'({i});", alternating_branch,
                    (2 * DEEP_LARGE + DEEP_LARGE // 4 - 3, 2 * DEEP_LARGE)), RATIO_MIN, RATIO_MAX,
    r'reorder')

# Likewise with each branch holding an output
test.op_count_ok(
    deep_verilation(SIZE_SMALL, lambda i: f"q <= q + 63'({i});",
                    lambda i: ['$write("%x", in);', f"y <= y + 63'({i});"],
                    (SIZE_SMALL + SIZE_SMALL // 4 - 2, 0)),
    deep_verilation(SIZE_LARGE, lambda i: f"q <= q + 63'({i});",
                    lambda i: ['$write("%x", in);', f"y <= y + 63'({i});"],
                    (SIZE_LARGE + SIZE_LARGE // 4 - 2, 0)), RATIO_MIN, RATIO_MAX, r'reorder')

# Likewise with each list first reading the variables the branches access
test.op_count_ok(
    deep_verilation(DEEP_SMALL, lambda i: f"q <= q + y + z + 63'({i});", alternating_branch,
                    (2 * DEEP_SMALL + DEEP_SMALL // 4 - 3, 2 * DEEP_SMALL)),
    deep_verilation(DEEP_LARGE, lambda i: f"q <= q + y + z + 63'({i});", alternating_branch,
                    (2 * DEEP_LARGE + DEEP_LARGE // 4 - 3, 2 * DEEP_LARGE)), RATIO_MIN, RATIO_MAX,
    r'reorder')

# Likewise with each branch firing an event whose trigger reads variables in its 'iff'
fire_others = [
    "event ev;", "logic [62:0] g1;", "logic [62:0] g2;",
    "always @(ev iff (g1[0] || g2[1])) z = z + 63'(1);"
]
test.op_count_ok(
    deep_verilation(DEEP_SMALL, lambda i: f"q <= q + 63'({i});",
                    lambda i: ["-> ev;", f"y <= y + 63'({i});"],
                    (DEEP_SMALL + DEEP_SMALL // 4 - 2, 0), fire_others),
    deep_verilation(DEEP_LARGE, lambda i: f"q <= q + 63'({i});",
                    lambda i: ["-> ev;", f"y <= y + 63'({i});"],
                    (DEEP_LARGE + DEEP_LARGE // 4 - 2, 0), fire_others), RATIO_MIN, RATIO_MAX,
    r'reorder')

test.passes()
