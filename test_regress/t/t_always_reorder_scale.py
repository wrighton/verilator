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

if test.have_dev_gcov:
    test.skip("Too slow with code coverage")

SIZE_RATIO = 4
SIZE_SMALL = 512
SIZE_LARGE = SIZE_SMALL * SIZE_RATIO
RATIO_MIN = 3
RATIO_MAX = 8  # Linear scaling gives 4x, quadratic gives 16x


def verilation(n):
    # Long blocks of statements writing a variable that later statements read, by blocking and by
    # nonblocking assignments, of nonblocking assignments alternating between two variables, each
    # reading the other, and of nonblocking assignments whose variables another one reads, joined
    # only through a variable written by blocking assignments that they read, and of many
    # branches, each holding nonblocking assignments reading each other's variables
    test.top_filename = f"{test.obj_dir}/t_{n}.v"
    with open(test.top_filename, "w", encoding="utf8") as f:
        f.write("module t(input logic clk, input logic [62:0] in, output logic [62:0] out);\n")
        f.write("  logic [62:0] r;\n")
        f.write("  logic [62:0] q;\n")
        f.write("  logic [62:0] y;\n")
        f.write("  logic [62:0] z;\n")
        f.write("  logic [62:0] s1;\n")
        f.write("  logic [62:0] s2;\n")
        f.write("  logic [62:0] s3;\n")
        f.write("  logic [62:0] b1;\n")
        f.write("  logic [62:0] b2;\n")
        f.write("  always_ff @(posedge clk) begin\n")
        f.write("    logic [62:0] v;\n")
        f.write("    v = r ^ in;\n")
        for i in range(n):
            f.write(f"    v = (v << 1) ^ (v >> 3) ^ 63'(in[{i % 63}]);\n")
        f.write("    r <= v;\n")
        f.write("  end\n")
        f.write("  always_ff @(posedge clk) begin\n")
        f.write("    logic [62:0] a;\n")
        for i in range(n):
            f.write(f"    a = q ^ 63'(in[{i % 63}]);\n")
            f.write(f"    q <= a ^ 63'({i});\n")
        f.write("  end\n")
        f.write("  always_ff @(posedge clk) begin\n")
        for i in range(n):
            f.write(f"    y <= (z << 3) ^ in ^ 63'({i});\n")
            f.write(f"    z <= (y << 1) + in + 63'({i});\n")
        f.write("  end\n")
        f.write("  always_ff @(posedge clk) begin\n")
        f.write("    logic [62:0] m;\n")
        for i in range(n):
            f.write(f"    m = in ^ 63'({i});\n")
            f.write("    s1 <= m;\n")
            f.write(f"    s2 <= s1 ^ 63'({i});\n")
            f.write("    s3 <= m + s2;\n")
        f.write("  end\n")
        f.write("  always_ff @(posedge clk) begin\n")
        for i in range(n):
            f.write(f"    if (in[{i % 63}]) begin\n")
            f.write(f"      b1 <= (b2 << 3) ^ in ^ 63'({i});\n")
            f.write(f"      b2 <= (b1 << 1) + in + 63'({i});\n")
            f.write("    end\n")
        f.write("  end\n")
        f.write("  assign out = r ^ q ^ y ^ z ^ s3 ^ b1 ^ b2;\n")
        f.write("endmodule\n")
    # Each blocking write of v and of m, and each write of a or q and each branch but the last,
    # comes ahead of a reader; two counted for each pair of alternating assignments, each group
    # joined through m and each branch
    return compile_counted(6 * n - 2, 6 * n)


def compile_counted(ignored, crossed):
    # Without splitting, so each block is reordered whole
    test.compile(verilator_flags2=[
        "--stats", "-fno-split", "--debug", "--debugi 0", "--dumpi-tree 0", "--no-debug-check"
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


test.timeout(120)

test.op_count_ok(verilation(SIZE_SMALL), verilation(SIZE_LARGE), RATIO_MIN, RATIO_MAX, r'reorder')

test.passes()
