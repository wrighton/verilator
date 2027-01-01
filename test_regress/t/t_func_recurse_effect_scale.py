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

PAIRS = 800

# A chain of functions without side effects, each calling the next, and pairs of functions
# calling each other, and the chain, with a side effect
test.top_filename = f"{test.obj_dir}/{test.name}.v"
with open(test.top_filename, "w", encoding="utf8") as fh:
    fh.write("module t;\n  int calls;\n  bit b;\n")
    for i in range(PAIRS):
        call = f" + c{i + 1}(n)" if i + 1 < PAIRS else ""
        fh.write(f"  function automatic int c{i}(int n); return n + {i}{call}; endfunction\n")
    for i in range(PAIRS):
        fh.write(f"  function automatic int f{i}(int n);\n")
        fh.write(f"    return n <= 0 ? 0 : g{i}(n - 1) + c0(n);\n  endfunction\n")
        fh.write(f"  function automatic int g{i}(int n);\n    int r;\n")
        fh.write(f"    r = n <= 0 ? 0 : f{i}(n - 1);\n    calls = calls + 1;\n")
        fh.write("    return r;\n  endfunction\n")
    fh.write("  initial begin\n")
    for i in range(PAIRS):
        fh.write(f"    if (f{i}(2) > 7) b = 1;\n")
    fh.write("    $finish;\n  end\nendmodule\n")

test.compile(verilator_flags2=["--stats", "--unlimited-stack"], verilator_make_gmake=False)

# Linear in the pairs (about 180 each here); asking for the chain again for each pair was
# quadratic (about 10000 each)
purities = int(test.file_grep(test.stats, r'Optimizations, Purities computed\s+(\d+)')[0])
if purities > 400 * PAIRS:
    test.error(f"{purities} purities computed for {PAIRS} pairs of functions")

test.passes()
