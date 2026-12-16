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
test.top_filename = test.obj_dir + "/" + test.name + ".v"

# Many context DPI imports, each of which may call any of many DPI exports, called by clocked
# logic, and one unrelated procedure kept from being combinational: deciding which procedures
# to keep considers the calls from the imports to the exports through one shared node, so a
# number of call edges linear in the number of functions, counted by --stats
SIZE = 4000
MAX_EDGES_PER_FUNCTION = 4
# Seconds a run may take
RUN_TIMEOUT = 900


def gen(fh):
    fh.write("module t (input logic clk, input logic a, d, output logic kz, output int r);\n")
    for k in range(SIZE):
        fh.write(f'  import "DPI-C" context function int imp_{k}(int x);\n')
        fh.write(f'  export "DPI-C" function exp_{k};\n')
        fh.write(f"  function int exp_{k}(int x);\n    return x + {k};\n  endfunction\n")
    fh.write("  always @(posedge clk) begin\n    int acc;\n    acc = 0;\n")
    for k in range(SIZE):
        fh.write(f"    acc = acc + imp_{k}(acc);\n")
    fh.write("    r <= acc;\n  end\n")
    fh.write("  always @(a) kz = a;\n")
    fh.write("  always @(posedge clk) kz <= d;\n")
    fh.write("endmodule\n")


def stat(stats, name):
    match = re.search(name + r'\s+(\d+)', stats)
    if not match:
        test.error(f"No statistic '{name}'")
        return 0
    return int(match.group(1))


with open(test.top_filename, 'w', encoding="utf8") as fh:
    gen(fh)
mdir = test.obj_dir + "/lint"
with open(mdir + ".log", "w", encoding="utf8") as logfh:
    subprocess.run([
        os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--lint-only", "--stats", "--Mdir", mdir,
        test.top_filename
    ],
                   stdout=logfh,
                   stderr=subprocess.STDOUT,
                   timeout=RUN_TIMEOUT,
                   check=True)
with open(test.glob_one(mdir + "/*__stats.txt"), "r", encoding="utf8") as fh:
    text = fh.read()
kept = stat(text, r'Active, always not combinational, writes NBA target')
if kept != 1:
    test.error(f"{kept} procedures kept from being combinational, expected 1")
edges = stat(text, r'Active, call edges deciding which to keep')
if edges > MAX_EDGES_PER_FUNCTION * SIZE:
    test.error(f"{edges} call edges for {SIZE} imports and exports")

test.passes()
