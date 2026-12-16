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

# Checking blocking writes in always procedures for overlapping nonblocking assignments examines
# a number of NBA ranges per write that grows no faster than the logarithm of their number,
# counted by --stats, for blocking writes of elements of an array under their own event
# controls, and nonblocking assignments to other elements of it, or to the same ones. Disjoint
# bits of one element of an array, a part not exactly known, which later passes split, do not
# keep 8000 such procedures from being combinational.
SIZE = 16000
# Seconds a run may take
RUN_TIMEOUT = 600

SUB_SIZE = 8000


def gen(fh, kind):
    size = SUB_SIZE if kind == "subelement" else SIZE
    fh.write(f"module t (input bit clk, input bit [{size - 1}:0] a, d,\n")
    fh.write(f"          output bit q[{2 * size}]);\n")
    fh.write(f"  for (genvar i = 0; i < {size}; ++i) begin : g\n")
    if kind == "subelement":
        fh.write("    logic [7:0] x[4];\n")
        fh.write("    always @(a[i]) x[0][0] = a[i];\n")
        fh.write("    always @(posedge clk) x[0][1] <= d[i];\n")
        fh.write("    assign q[i] = x[0][0] ^ x[0][1];\n")
    else:
        fh.write("    always @(a[i]) q[i] = a[i];\n")
        fh.write(
            f"    always @(posedge clk) q[{size if kind == 'disjoint' else 0} + i] <= d[i];\n")
    fh.write("  end\nendmodule\n")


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


for kind, nkept in (("disjoint", 0), ("same", SIZE), ("subelement", 0)):
    filename = f"{test.obj_dir}/t_{kind}.v"
    with open(filename, 'w', encoding="utf8") as fh:
        gen(fh, kind)
    mdir = f"{test.obj_dir}/t_{kind}"
    with open(mdir + ".log", "w", encoding="utf8") as logfh:
        subprocess.run([
            os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--lint-only", "--stats",
            "--unroll-limit",
            str(2 * SIZE), "--Mdir", mdir, filename
        ],
                       stdout=logfh,
                       stderr=subprocess.STDOUT,
                       timeout=RUN_TIMEOUT,
                       check=True)
    with open(test.glob_one(mdir + "/*__stats.txt"), "r", encoding="utf8") as fh:
        text = fh.read()
    kept = stat(text, r'Active, always not combinational, writes NBA target')
    if kept != nkept:
        test.error(f"{kind}: {kept} procedures kept from being combinational")
    if kind == "subelement" and stat(
            text, r'Optimizations, Active, always made combinational') < SUB_SIZE:
        test.error(f"{kind}: procedures not made combinational")
    queries = stat(text, r'Active, NBA target overlap queries')
    steps = stat(text, r'Active, NBA target overlap search steps')
    if queries < SUB_SIZE or steps > max_steps(queries, SIZE, 2):
        test.error(f"{kind}: {steps} steps for {queries} queries")

test.passes()
