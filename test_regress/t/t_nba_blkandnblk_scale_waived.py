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

# Many instances of an interface, each with a member written by a nonblocking assignment in the
# interface and by a blocking assignment through a virtual interface in an always procedure,
# with BLKANDNBLK waived: no procedure is kept from being combinational, so reporting the
# overlaps takes no second pass over the writes, counted by --stats. The count is exactly 0 at
# any size; the shape is quadratic in the parent already, so the size is kept small.
SIZE = 2000
# Seconds a run may take
RUN_TIMEOUT = 900


def gen(fh):
    fh.write("interface ifc (input logic clk);\n  logic [7:0] x = 0;\n")
    fh.write("  always @(posedge clk) x <= 8'h55;\nendinterface\n")
    fh.write("module t (input logic clk, input logic a);\n")
    fh.write(f"  ifc i[{SIZE}] (clk);\n  virtual ifc v[{SIZE}];\n")
    fh.write(f"  for (genvar k = 0; k < {SIZE}; ++k) begin : g\n")
    fh.write("    initial v[k] = i[k];\n    always @(a) v[k].x = {8{a}};\n  end\n")
    fh.write("endmodule\n")


def stat(stats, name):
    match = re.search(name + r'\s+(\d+)', stats)
    if not match:
        test.error(f"No statistic '{name}'")
        return 0
    return int(match.group(1))


top = test.obj_dir + "/" + test.name + ".v"
with open(top, 'w', encoding="utf8") as fh:
    gen(fh)
mdir = test.obj_dir + "/lint"
with open(mdir + ".log", "w", encoding="utf8") as logfh:
    subprocess.run([
        os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--lint-only", "--stats",
        "-Wno-BLKANDNBLK", "-Wno-MULTIDRIVEN", "--Mdir", mdir, top
    ],
                   stdout=logfh,
                   stderr=subprocess.STDOUT,
                   timeout=RUN_TIMEOUT,
                   check=True)
with open(test.glob_one(mdir + "/*__stats.txt"), "r", encoding="utf8") as fh:
    text = fh.read()
kept = stat(text, r'Active, always not combinational, writes NBA target')
if kept != 0:
    test.error(f"{kept} procedures kept from being combinational, expected 0")
passes = stat(text, r'NBA, overlaps reported found again with kept writes')
if passes != 0:
    test.error(f"{passes} overlaps found again with no procedure kept")

test.passes()
