#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt_all')

if not test.have_solver:
    test.skip("No constraint solver installed")

test.timeout(120)

DEPTH = 24

# A chain of objects of classes merged into the solve at run time, each holding the next by two
# rand class handles: each object is merged once, not once per path to it, which is 2**DEPTH
# for the last, and meets the constraints read through both handles (IEEE 1800-2023 18.5.2)
test.top_filename = f"{test.obj_dir}/t_randomize_merged_shared_once.v"
with open(test.top_filename, "w", encoding="utf8") as fh:
    fh.write("""// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on
""")
    fh.write(f"class C{DEPTH};\n  rand bit [15:0] v;\n  int pre;\n")
    fh.write("  function void pre_randomize();\n    ++pre;\n  endfunction\nendclass\n")
    fh.write(f"class C{DEPTH}D extends C{DEPTH};\n  constraint d {{v < 16'd60000;}}\nendclass\n")
    for k in range(DEPTH - 1, -1, -1):
        fh.write(f"class C{k};\n  rand C{k + 1} a;\n  rand C{k + 1} b;\n  rand bit [15:0] v;\n")
        fh.write("  int pre;\n")
        fh.write("  constraint c {a.v > v; b.v < v + 16'd100;}\n")
        fh.write("  function void pre_randomize();\n    ++pre;\n  endfunction\nendclass\n")
        # Its objects are merged by their own class, as a derived class declares constraints
        fh.write(f"class C{k}D extends C{k};\n  constraint d {{v < 16'd60000;}}\nendclass\n")
    fh.write("module t;\n  initial begin\n")
    for k in range(DEPTH + 1):
        fh.write(f"    automatic C{k}D o{k} = new;\n")
    fh.write("    int res;\n")
    for k in range(DEPTH):
        fh.write(f"    o{k}.a = o{k + 1};\n    o{k}.b = o{k + 1};\n")
    fh.write("    repeat (3) begin\n      res = o0.randomize();\n      `checkd(res, 1);\n")
    for k in range(DEPTH):
        fh.write(f"      `checkd(o{k + 1}.v > o{k}.v && o{k + 1}.v < o{k}.v + 16'd100, 1'b1);\n")
    fh.write("    end\n")
    # Each object's basic randomization and pre_randomize() run once per call
    for k in range(DEPTH + 1):
        fh.write(f"    `checkd(o{k}.pre, 3);\n")
    fh.write("    $write(\"*-* All Finished *-*\\n\");\n    $finish;\n  end\nendmodule\n")

test.compile()

test.execute()

test.passes()
