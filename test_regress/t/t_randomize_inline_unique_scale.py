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

if not test.have_solver:
    test.skip("No constraint solver installed")

CALLS = 400

# Many inline randomize() with calls of a class, each with a foreach over a whole array under a
# uniqueness constraint, of the class or of the call. Whether an array is unique was a walk of
# the class, which each lowered call makes larger, for each foreach: quadratic in the calls.
test.top_filename = f"{test.obj_dir}/t_randomize_inline_unique_scale.v"
with open(test.top_filename, "w", encoding="utf8") as fh:
    fh.write("class Base;\n  rand bit [3:0] b[4];\n  constraint c_b {unique {b};}\nendclass\n")
    fh.write("class Item extends Base;\n  rand bit [3:0] a[4];\n  rand bit [3:0] w;\n")
    fh.write("endclass\n")
    fh.write("module t;\n  Item it;\n  int ok;\n")
    for i in range(CALLS):
        fh.write(f"  task automatic call{i}();\n")
        fh.write("    ok = it.randomize() with {\n")
        fh.write(f"      w == 4'd{i % 16};\n")
        fh.write(f"      foreach (b[k]) b[k] < 4'd{4 + i % 12};\n")
        fh.write(f"      unique {{a}};\n      foreach (a[k]) a[k] < 4'd{4 + i % 12};\n")
        fh.write("    };\n")
        fh.write("    if (ok != 1 || it.w != 4'd%d) $stop;\n" % (i % 16))
        fh.write("    foreach (it.a[k]) for (int j = 0; j < k; ++j)\n")
        fh.write("      if (it.a[j] == it.a[k] || it.b[j] == it.b[k]) $stop;\n")
        fh.write("  endtask\n")
    fh.write("  initial begin\n    it = new;\n")
    for i in range(CALLS):
        fh.write(f"    call{i}();\n")
    fh.write("    $write(\"*-* All Finished *-*\\n\");\n    $finish;\n  end\nendmodule\n")

test.compile(verilator_flags2=["--stats"])

# Each foreach registers the values of its unique array, of the class or of the call
test.file_grep(test.stats, r'Randomize, Unique array domains\s+(\d+)', 2 * CALLS)
# Each class, and its base, walked once for their uniqueness constraints
test.file_grep(test.stats, r'Randomize, Classes walked for their uniqueness constraints\s+(\d+)',
               2)

test.execute()

test.passes()
