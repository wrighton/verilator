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
test.top_filename = test.obj_dir + "/" + test.name + ".v"

# Processes delaying an update, with a constant or a variable delay, among many independent other
# statements, are split as without the delays, so each part stays small for reordering and the
# other updates stay simple
N = 2000

with open(test.top_filename, "w", encoding="utf8") as fh:
    fh.write("`timescale 1ns / 1ps\n")
    fh.write("module t (input bit clk, input bit [7:0] dly, input bit [" + str(N - 1) +
             ":0] en, input bit [" + str(N) + ":0] d, output bit q_c, output bit q_v")
    for i in range(N):
        fh.write(",\n  output bit x" + str(i) + ", output bit y" + str(i))
    for i in range(N + 1):
        fh.write(",\n  output bit s" + str(i))
    fh.write(");\n")
    for name, delay, target in (("c", "1", "x"), ("v", "dly", "y")):
        fh.write("  always @(posedge clk) begin\n    q_" + name + " <= #(" + delay + ") d[0];\n")
        for i in range(N):
            fh.write("    if (en[" + str(i) + "]) " + target + str(i) + " <= d[" + str(i + 1) +
                     "];\n")
        fh.write("  end\n")
    fh.write("  always @(posedge clk) begin\n    s0 <= #(dly) d[0];\n")
    for i in range(1, N + 1):
        fh.write("    s" + str(i) + " <= s" + str(i - 1) + ";\n")
    fh.write("  end\nendmodule\n")

test.compile(verilator_flags2=['--cc', '--timing', '--stats', '-Wno-ZERODLY'],
             verilator_make_gmake=False,
             verilator_make_gcc=False)

# Each process is split into a part per statement
test.file_grep(test.stats, r'Optimizations, Split always\s+(\d+)', 3 * N)
# Only the delayed updates need the global NBA queue, their parts still suspendable
test.file_grep(test.stats, r'NBA, variables using GenericGlobal scheme\s+(\d+)', 3)
test.file_grep(test.stats, r'Timing, suspendable processes\s+(\d+)', 3)

test.passes()
