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

DEPTH = 10

# A read through a null class handle in the constraints of an object merged into the solve at
# run time fails the call (IEEE 1800-2023 18.5.12): of an object of a class reached along many
# paths, merged for its paths, and of an object of a class whose derived class declares
# constraints
test.top_filename = f"{test.obj_dir}/t_constraint_merged_null_read.v"
with open(test.top_filename, "w", encoding="utf8") as fh:
    fh.write("""// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on
class Leaf;
  rand bit [7:0] x;
  Leaf alt;  // Not rand: its value is read as state
  constraint c {alt.x != x;}
endclass
""")
    # Each class holds the next three, a class graph of many paths to the same classes
    for k in range(DEPTH - 1, -1, -1):
        holds = list(range(k + 1, min(k + 4, DEPTH)))
        fh.write(f"class D{k};\n")
        for n, j in enumerate(holds):
            fh.write(f"  rand D{j} h{n};\n")
        fh.write("  rand Leaf leaf;\n  rand bit [7:0] v;\n  constraint k {v == leaf.x;}\n")
        # Reading the objects held, so their constraints are solved with these
        for n, j in enumerate(holds):
            fh.write(f"  constraint r{n} {{h{n}.v != v + 8'd1;}}\n")
        fh.write("  function new;\n")
        for n, j in enumerate(holds):
            fh.write(f"    h{n} = new;\n")
        fh.write("    leaf = new;\n  endfunction\n")
        fh.write("  function void set_alt(Leaf a);\n    leaf.alt = a;\n")
        for n, j in enumerate(holds):
            fh.write(f"    h{n}.set_alt(a);\n")
        fh.write("  endfunction\nendclass\n")
    fh.write("""class Base;
  rand bit [7:0] x;
  Base alt;  // Not rand: its value is read as state
  constraint c {alt.x != x;}
endclass
class Derived extends Base;
  constraint d {x > 8'd3;}
endclass
class Holder;
  rand Base b;
  rand bit [7:0] y;
  constraint c {b.x > y;}
endclass
module t;
  initial begin
    automatic D0 d = new;
    automatic Holder h = new;
    automatic Derived o = new;
    automatic Leaf a = new;
    int res;
    // A leaf deep in the graph reads through a null handle
    d.set_alt(a);
    d.h2.h2.h2.leaf.alt = null;
    d.h2.h2.h2.leaf.x = 8'd77;
    d.v = 8'd5;
    res = d.randomize();
    `checkd(res, 0);
    `checkd(d.h2.h2.h2.leaf.x, 8'd77);
    `checkd(d.v, 8'd5);
    d.h2.h2.h2.leaf.alt = a;
    res = d.randomize();
    `checkd(res, 1);
    `checkd(d.v, d.leaf.x);
    `checkd(d.h2.h2.h2.leaf.x != a.x, 1'b1);
    // An object of a class whose derived class declares constraints
    h.b = o;
    o.x = 8'd200;
    h.y = 8'd9;
    res = h.randomize();
    `checkd(res, 0);
    `checkd(o.x, 8'd200);
    `checkd(h.y, 8'd9);
    o.alt = new;
    res = h.randomize();
    `checkd(res, 1);
    `checkd(o.x > h.y, 1'b1);
    `checkd(o.x > 8'd3, 1'b1);
    `checkd(o.x != o.alt.x, 1'b1);
    $write("*-* All Finished *-*\\n");
    $finish;
  end
endmodule
""")

test.compile(verilator_flags2=["--stats"])

# The leaves are merged for their paths
test.file_grep(test.stats, r'Randomize, Classes merged at runtime for their paths\s+[1-9]')

test.execute()

test.file_grep(test.run_log_filename, r"reads 'alt\.x', a member of a null handle")

test.passes()
