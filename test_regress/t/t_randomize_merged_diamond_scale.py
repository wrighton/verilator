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

DEPTHS = (8, 12, 16, 20)

# Class graphs whose classes are merged into the solve at run time for their paths, each class
# holding the next by two rand class handles to one object: each object is merged, and its basic
# randomization run, once per call, not once per path to it (2**d for the last)
test.top_filename = f"{test.obj_dir}/t_randomize_merged_diamond_scale.v"
with open(test.top_filename, "w", encoding="utf8") as fh:
    fh.write("""// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on
""")
    for d in DEPTHS:
        # The leaf, shared by all the paths, counts its pre_randomize() calls
        fh.write(f"class L{d}_{d};\n  rand bit [7:0] x;\n  int pre;\n")
        fh.write("  constraint c {x > 8'd50; x < 8'd100;}\n")
        fh.write("  function void pre_randomize();\n    ++pre;\n  endfunction\nendclass\n")
        for k in range(d - 1, -1, -1):
            fh.write(f"class L{d}_{k};\n  rand L{d}_{k + 1} a;\n  rand L{d}_{k + 1} b;\n")
            fh.write("  rand bit [7:0] x;\n  constraint c {x <= a.x; x <= b.x;}\nendclass\n")
    fh.write("module t;\n  initial begin\n    int res;\n")
    for d in DEPTHS:
        fh.write(f"    begin\n      automatic L{d}_0 r = new;\n")
        last = "r"
        for k in range(1, d + 1):
            fh.write(f"      begin\n        automatic L{d}_{k} n = new;\n")
            fh.write(f"        {last}.a = n;\n        {last}.b = n;\n      end\n")
            last += ".a"
        fh.write(
            "      repeat (3) begin\n        res = r.randomize();\n        `checkd(res, 1);\n")
        fh.write(f"        `checkd({last}.x > 8'd50 && {last}.x < 8'd100, 1'b1);\n")
        fh.write(f"        `checkd(r.x <= {last}.x, 1'b1);\n      end\n")
        # Once per call, not once per path to it
        fh.write(f"      `checkd({last}.pre, 3);\n    end\n")
    fh.write("    $write(\"*-* All Finished *-*\\n\");\n    $finish;\n  end\nendmodule\n")

test.compile(verilator_flags2=["--stats"])

test.file_grep(test.stats, r'Randomize, Classes merged at runtime for their paths\s+(\d+)',
               sum(DEPTHS))

solver_log = test.obj_dir + "/solver.log"
test.execute(
    all_run_flags=["+verilator+rand+sampler+solver", "+verilator+solver+file+" + solver_log])

# The solver log is read, as no result in Verilog tells an object merged once from one merged
# once per path: each solve declares the 2*d + 1 variables of its graph and asserts 3*d + 3
# constraints, once for each object, where merging each object once per path asserted about
# 2**(d + 2)
with open(solver_log, "r", encoding="utf8") as fh:
    blocks = [b for b in fh.read().split("(reset)") if "check-sat" in b and "(assert" in b]
counts = sorted({(b.count("(declare-fun"), b.count("(assert")) for b in blocks})
expected = sorted({(2 * d + 1, 3 * d + 3) for d in DEPTHS})
if counts != expected:
    test.error(f"Solves declared and asserted {counts}, expected {expected}")

test.passes()
