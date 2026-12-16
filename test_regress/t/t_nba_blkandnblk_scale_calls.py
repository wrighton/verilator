#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import os
import re
import subprocess

import vltest_bootstrap

test.scenarios('vlt')

# Finding the functions an 'always_ff' may call, and the code that reaches functions writing what
# a nonblocking assignment writes ('opaque'), take a number of call edges and visits linear in
# the number of functions and calls, counted by --stats, with one unrelated procedure kept from
# being combinational:
# - context DPI imports, each of which may call any DPI export
# - calls of a virtual function, each of which may dispatch to any of its overrides, each
#   override followed once, in a chain of overrides or many overriding one function, also where
#   interface classes reach one by many paths, from an 'always_ff' or from combinational logic;
#   the functions those may call are only looked for when a function has a nonblocking
#   assignment
SIZE = 4000
MAX_EDGES_PER_FUNCTION = 6
MAX_VISITS_PER_FUNCTION = 4
# Number of classes overriding the virtual function, and of calls of it
VIRTUAL_SIZE = 2000
# Levels of interface classes each extending both of the level below, so 2 ** DIAMOND_LEVELS
# paths reach the class implementing them all
DIAMOND_LEVELS = 16
# Seconds a run may take
RUN_TIMEOUT = 900


def gen_dpi(fh, opaque):
    fh.write("module t (input logic clk, input logic a, d,\n")
    fh.write(f"          input logic [{SIZE - 1}:0] dq, output logic kz, output int r);\n")
    fh.write(f"  logic [{SIZE - 1}:0] q;\n")
    for k in range(SIZE):
        fh.write(f'  import "DPI-C" context function int imp_{k}(int x);\n')
        fh.write(f'  export "DPI-C" function exp_{k};\n')
        fh.write(f"  function int exp_{k}(int x);\n")
        if opaque:
            fh.write(f"    q[{k}] = x[0];\n")
        fh.write(f"    return x + {k};\n  endfunction\n")
    fh.write("  always @(posedge clk) begin\n    int acc;\n    acc = 0;\n")
    for k in range(SIZE):
        fh.write(f"    acc = acc + imp_{k}(acc);\n")
    fh.write("    r <= acc;\n    q <= dq;\n  end\n")
    fh.write("  always @(a) kz = a;\n")
    fh.write("  always @(posedge clk) kz <= d;\n")
    fh.write("endmodule\n")


def gen_virtual(fh, caller, nba, wide=False):
    fh.write("class C0;\n  static int s;\n  virtual function void f();\n")
    if nba:
        fh.write("    s <= 1;\n")
    fh.write("  endfunction\nendclass\n")
    for k in range(1, VIRTUAL_SIZE):
        base = 0 if wide else k - 1
        fh.write(f"class C{k} extends C{base};\n  virtual function void f();\n")
        fh.write("  endfunction\nendclass\n")
    fh.write("module t (input logic clk, input logic a, d, output logic kz);\n")
    fh.write("  C0 c;\n  initial c = new;\n")
    if caller == "ff":
        fh.write("  always_ff @(posedge clk) begin\n")
        for k in range(VIRTUAL_SIZE):
            fh.write("    c.f();\n")
        fh.write("  end\n")
    else:
        for k in range(VIRTUAL_SIZE):
            fh.write("  always_comb c.f();\n")
    fh.write("  always @(a) kz = a;\n")
    fh.write("  always @(posedge clk) kz <= d;\n")
    fh.write("endmodule\n")


def gen_diamond(fh):
    for name in ("A0", "B0"):
        fh.write(f"interface class {name};\n  pure virtual function void f();\nendclass\n")
    for k in range(1, DIAMOND_LEVELS):
        for name in ("A", "B"):
            fh.write(f"interface class {name}{k} extends A{k - 1}, B{k - 1};\n")
            fh.write("  pure virtual function void f();\nendclass\n")
    top = DIAMOND_LEVELS - 1
    fh.write(f"class C implements A{top}, B{top};\n  static int s;\n")
    fh.write("  virtual function void f();\n    s <= 1;\n  endfunction\nendclass\n")
    fh.write("module t (input logic clk, input logic a, d, output logic kz);\n")
    fh.write("  A0 h;\n  initial begin\n    C c;\n    c = new;\n    h = c;\n  end\n")
    fh.write("  always_ff @(posedge clk) h.f();\n")
    fh.write("  always @(a) kz = a;\n")
    fh.write("  always @(posedge clk) kz <= d;\n")
    fh.write("endmodule\n")


def stat(stats, name):
    match = re.search(name + r'\s+(\d+)', stats)
    if not match:
        test.error(f"No statistic '{name}'")
        return 0
    return int(match.group(1))


def verilate(variant, gen):
    top = test.obj_dir + "/" + variant + ".v"
    with open(top, 'w', encoding="utf8") as fh:
        gen(fh)
    mdir = test.obj_dir + "/" + variant
    with open(mdir + ".log", "w", encoding="utf8") as logfh:
        subprocess.run([
            os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--lint-only", "--stats",
            "-Wno-BLKANDNBLK", "-Wno-COMBDLYCALL", "--Mdir", mdir, top
        ],
                       stdout=logfh,
                       stderr=subprocess.STDOUT,
                       timeout=RUN_TIMEOUT,
                       check=True)
    with open(test.glob_one(mdir + "/*__stats.txt"), "r", encoding="utf8") as fh:
        return fh.read()


def check(variant, gen, size, max_ff_edges, max_comb_edges=0):
    text = verilate(variant, gen)
    kept = stat(text, r'Active, always not combinational, writes NBA target')
    if kept != 1:
        test.error(f"{variant}: {kept} procedures kept from being combinational, expected 1")
    ff_edges = stat(text, r'Active, call edges finding what always_ff calls')
    if ff_edges > max_ff_edges:
        test.error(f"{variant}: {ff_edges} call edges from always_ff for {size} functions")
    comb_edges = stat(text, r'Active, call edges finding what combinational logic calls')
    if comb_edges > max_comb_edges:
        test.error(f"{variant}: {comb_edges} call edges from combinational logic for {size}"
                   " functions")
    visits = stat(text, r'NBA, callers visited finding writes in functions')
    if visits > MAX_VISITS_PER_FUNCTION * size:
        test.error(f"{variant}: {visits} callers visited for {size} functions")


check("dpi_opaque", lambda fh: gen_dpi(fh, True), SIZE, 0)
check("virtual_ff_nba", lambda fh: gen_virtual(fh, "ff", True), VIRTUAL_SIZE,
      MAX_EDGES_PER_FUNCTION * VIRTUAL_SIZE)
check("virtual_wide_ff_nba", lambda fh: gen_virtual(fh, "ff", True, wide=True), VIRTUAL_SIZE,
      MAX_EDGES_PER_FUNCTION * VIRTUAL_SIZE)
check("virtual_comb_nba", lambda fh: gen_virtual(fh, "comb", True, wide=True), VIRTUAL_SIZE, 0,
      MAX_EDGES_PER_FUNCTION * VIRTUAL_SIZE)
check("virtual_diamond", gen_diamond, 2 * DIAMOND_LEVELS + 1,
      MAX_EDGES_PER_FUNCTION * (2 * DIAMOND_LEVELS + 1))
# With no nonblocking assignment in a function, the functions an 'always_ff' or combinational
# logic calls are not looked for
check("virtual_ff", lambda fh: gen_virtual(fh, "ff", False), VIRTUAL_SIZE, 0)
check("virtual_comb", lambda fh: gen_virtual(fh, "comb", False, wide=True), VIRTUAL_SIZE, 0, 0)

test.passes()
