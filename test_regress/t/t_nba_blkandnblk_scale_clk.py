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

# Checking blocking writes in clocked logic for overlapping nonblocking assignments examines a
# number of NBA ranges per write that grows no faster than the logarithm of their number,
# counted by --stats, for:
#  - many procedures each writing one bit of a variable by a blocking assignment, and as many
#    writing another bit by a nonblocking assignment;
#  - blocking writes of bits of a variable and nonblocking assignments to it, all in one
#    procedure, so the same code as each other, which need not be ordered.
# Seconds a run may take
RUN_TIMEOUT = 600


def gen_procs(fh, size):
    fh.write("module t (input clk, input logic a, output logic [7:0] q);\n")
    for _ in range(size):
        fh.write("  always @(posedge clk) q[0] = a;\n")
        fh.write("  always @(posedge clk) q[1] <= a;\n")
    fh.write("endmodule\n")


def gen_same(fh, size):
    fh.write("module t (input bit clk, input bit [7:0] a, b, output bit [7:0] q,\n")
    fh.write(f"          output bit o[{size}]);\n")
    fh.write("  always @(posedge clk) begin\n")
    for i in range(size):
        fh.write(f"    q[{i % 8}] = a[{i % 8}]; o[{i}] = q[{(i + 3) % 8}];")
        fh.write(f" q <= b ^ 8'd{i % 256};\n")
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


for gen, size in ((gen_procs, 20000), (gen_same, 8000)):
    filename = f"{test.obj_dir}/{gen.__name__}.v"
    with open(filename, 'w', encoding="utf8") as fh:
        gen(fh, size)
    mdir = f"{test.obj_dir}/{gen.__name__}"
    with open(mdir + ".log", "w", encoding="utf8") as logfh:
        subprocess.run([
            os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--lint-only", "--stats",
            "-fno-split", "-Wno-MULTIDRIVEN", "--Mdir", mdir, filename
        ],
                       stdout=logfh,
                       stderr=subprocess.STDOUT,
                       timeout=RUN_TIMEOUT,
                       check=True)
    with open(test.glob_one(mdir + "/*__stats.txt"), "r", encoding="utf8") as fh:
        text = fh.read()
    if stat(text, r'NBA, variables with blocking writes ordered before commit') != 0:
        test.error(f"{gen.__name__}: variables ordered, but no writes need it")
    queries = stat(text, r'NBA, overlap queries')
    steps = stat(text, r'NBA, overlap search steps')
    if queries < size or steps > max_steps(queries, size, 1):
        test.error(f"{gen.__name__}: {steps} steps for {queries} queries")

test.passes()
