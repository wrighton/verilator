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

# Many instances of an interface, each with a member written by a blocking assignment in
# combinational logic through a virtual interface, and by a nonblocking assignment directly,
# with one unrelated procedure kept from being combinational: deciding which procedures to keep
# considers the instances of the member once, not once per writer, so takes a number of steps
# linear in the number of instances, counted by --stats, also when BLKANDNBLK is waived, and
# when the writes overlap, so are reported
SIZE = 1600
# Seconds a run may take
RUN_TIMEOUT = 600


def gen(fh, bit):
    fh.write("interface I;\n  bit [1:0] q;\nendinterface\n")
    fh.write(f"module t (input bit clk, go, input bit [{SIZE - 1}:0] a, d,\n")
    fh.write(f"          output bit [{SIZE - 1}:0] y, output bit aux);\n")
    fh.write(f"  I i[{SIZE}] ();\n  virtual I h[{SIZE}];\n")
    fh.write(f"  for (genvar k = 0; k < {SIZE}; ++k) begin : g\n")
    fh.write("    initial h[k] = i[k];\n")
    fh.write(f"    always @* h[k].q[{bit}] = a[k];\n")
    fh.write("    always @(posedge clk) i[k].q[1] <= d[k];\n")
    fh.write("    assign y[k] = ^i[k].q;\n")
    fh.write("  end\n")
    fh.write("  always @(go) aux = go;\n")
    fh.write("  always @(posedge clk) aux <= !go;\n")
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


for name, bit, flags in (("disjoint", 0, []), ("disjoint_waived", 0, ["-Wno-BLKANDNBLK"]),
                         ("overlap_waived", 1, ["-Wno-BLKANDNBLK"])):
    filename = f"{test.obj_dir}/{name}.v"
    with open(filename, 'w', encoding="utf8") as fh:
        gen(fh, bit)
    mdir = f"{test.obj_dir}/{name}"
    with open(mdir + ".log", "w", encoding="utf8") as logfh:
        subprocess.run([
            os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--lint-only", "--stats", "--Mdir",
            mdir
        ] + flags + [filename],
                       stdout=logfh,
                       stderr=subprocess.STDOUT,
                       timeout=RUN_TIMEOUT,
                       check=True)
    with open(test.glob_one(mdir + "/*__stats.txt"), "r", encoding="utf8") as fh:
        text = fh.read()
    kept = stat(text, r'Active, always not combinational, writes NBA target')
    if kept != 1:
        test.error(f"{name}: {kept} procedures kept from being combinational, expected 1")
    steps = stat(text, r'Active, NBA target overlap search steps')
    # Per instance, two searches of up to all the instances' ranges
    if steps > max_steps(SIZE, SIZE, 2):
        test.error(f"{name}: {steps} steps for {SIZE} instances")

test.passes()
