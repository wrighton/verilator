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

# Many instances of an interface, each with a member written in part by a nonblocking
# assignment in the interface, and in another part by a blocking assignment in an always
# procedure through a virtual interface, with one unrelated procedure kept from being
# combinational: deciding which procedures to keep considers each write once, not once per
# instance, so takes a number of steps linear in the number of instances, counted by --stats
# (2000 instances: the parent itself takes memory superlinear in their number on this shape)
SIZE = 2000
# Seconds a run may take
RUN_TIMEOUT = 900


def gen(fh):
    fh.write("interface ifc (input logic clk, input logic [3:0] d);\n")
    fh.write("  logic [7:0] x;\n  always @(posedge clk) x[7:4] <= d;\nendinterface\n")
    fh.write("module t (input logic clk, input logic [3:0] a, d, output logic kz);\n")
    fh.write(f"  ifc i[{SIZE}] (.clk(clk), .d(d));\n  virtual ifc v[{SIZE}];\n")
    fh.write(f"  for (genvar k = 0; k < {SIZE}; ++k) begin : g\n")
    fh.write("    initial v[k] = i[k];\n")
    fh.write("    always @(a) v[k].x[3:0] = a;\n")
    fh.write("  end\n")
    fh.write("  always @(a) kz = a[0];\n")
    fh.write("  always @(posedge clk) kz <= d[0];\n")
    fh.write("endmodule\n")


def max_steps(queries, ranges, searches):
    """The most steps 'queries' binary searches each of 'searches' sorted sets of up to
    'ranges' ranges may take: one more than the bits of 'ranges' per search"""
    return queries * searches * (ranges.bit_length() + 1)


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
        os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--lint-only", "--stats",
        "--unroll-limit",
        str(2 * SIZE), "--Mdir", mdir, test.top_filename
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
steps = stat(text, r'Active, NBA target overlap search steps')
# Per instance, two searches of up to all the instances' ranges
if steps > max_steps(SIZE, SIZE, 2):
    test.error(f"{steps} steps for {SIZE} instances")
# Nor does noting the writes for reports take memory superlinear in it
noted = stat(text, r'NBA, blocking writes in kept logic noted for reports')
if noted > SIZE:
    test.error(f"{noted} writes noted for reports for {SIZE} instances")

test.passes()
