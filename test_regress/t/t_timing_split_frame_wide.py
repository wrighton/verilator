#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

# Wide automatic variables of calls inlined into a coroutine that outlining splits, moved into
# frames: reset on each call, kept apart between activations. The tree dumps show the frames.

import glob
import vltest_bootstrap

test.scenarios('vlt')

test.top_filename = f"{test.obj_dir}/t_timing_split_frame_wide.v"

TASKS = 5
INPUTS = 9

with open(test.top_filename, "w", encoding="utf8") as f:
    f.write("module t;\n")
    for i in range(TASKS):
        f.write(f"  task automatic call_{i}(input int n, output int r);\n")
        f.write("    int r1, r2;\n    logic [64:0] w65;\n    logic [99:0] w100;\n")
        f.write("    bit [127:0] b128;\n    logic [254:0] w255;\n    logic [99:0] wa[3];\n")
        # Reset on each call
        f.write("    if (w65 != 0 || w100 != 0 || b128 != 0 || w255 != 0) $stop;\n")
        f.write("    if (wa[0] != 0 || wa[1] != 0 || wa[2] != 0) $stop;\n")
        f.write("    w65 = {1'b1, 64'(n)};\n    w100 = {36'(n), 64'(n + 1)};\n")
        f.write("    b128 = {64'(n + 2), 64'(n)};\n    w255 = {w100, 27'(n), b128};\n")
        f.write("    wa[1] = w100 ^ 100'(n);\n")
        f.write("    r = n;\n    if (n > 0) begin\n")
        f.write(f"      call_{(i + 1) % TASKS}(n - 1, r1);\n")
        f.write(f"      call_{(i + 1) % TASKS}(n - 2, r2);\n")
        f.write("      r = r1 + r2 + 1;\n    end\n")
        if i == 0:
            f.write("    #1;\n")
        # Kept apart from the calls made meanwhile
        f.write("    if (w65 != {1'b1, 64'(n)} || w100 != {36'(n), 64'(n + 1)}) $stop;\n")
        f.write("    if (b128 != {64'(n + 2), 64'(n)} || w255 != {w100, 27'(n), b128}) $stop;\n")
        f.write("    if (wa[1] != (w100 ^ 100'(n)) || wa[0] != 0) $stop;\n")
        f.write("  endtask\n")
    # Expected result: r(n) = r(n - 1) + r(n - 2) + 1 for n > 0, else n
    f.write("  function automatic int f(int n);\n    int a, b, c;\n")
    f.write("    if (n <= 0) return n;\n    a = -1;\n    b = 0;\n")
    f.write("    for (int k = 1; k <= n; ++k) begin\n")
    f.write("      c = b + a + 1;\n      a = b;\n      b = c;\n    end\n")
    f.write("    return b;\n  endfunction\n")
    f.write("  initial begin\n    int r;\n")
    for n in range(INPUTS):
        f.write(f"    call_0({n}, r);\n    if (r != f({n})) $stop;\n")
    f.write('    $write("*-* All Finished *-*\\n");\n    $finish;\n  end\nendmodule\n')

test.compile(verilator_flags2=[
    '--binary', '--timing', '--stats', '--output-split-cfuncs 300', '--dump-tree',
    '--dump-tree-json'
])

test.execute()

test.file_grep(test.stats, r'Outline, frames made\s+(\d+)', 2)
test.file_grep(test.stats, r'Outline, variables moved into frames\s+(\d+)', 308)
test.file_grep(glob.glob(f"{test.obj_dir}/*_outline.tree")[0], r'STRUCTDTYPE.* \[FRAME\]')
test.file_grep(glob.glob(f"{test.obj_dir}/*_outline.tree.json")[0], r'"isFrame":true')

test.passes()
