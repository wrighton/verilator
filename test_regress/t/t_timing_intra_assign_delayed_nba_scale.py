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

# A shift register of many instances of a flop delaying its update, as 'q <= #1 d': each flop is
# static logic, so only the clock is a suspendable process, each update waits without a coroutine
# of its own, and the register shifts by a stage a cycle
N = 500

with open(test.top_filename, "w", encoding="utf8") as fh:
    fh.write("`timescale 1ps / 1ps\n")
    fh.write("module dflop (input logic clk, input logic d, output logic q);\n")
    fh.write("  always @(posedge clk) q <= #1 d;\nendmodule\n")
    fh.write("module t;\n")
    fh.write("  localparam int N = " + str(N) + ";\n")
    fh.write("  logic clk = 1'b0;\n  logic [N:0] c;\n  bit in = 1'b0;\n")
    fh.write("  bit hist[$];\n  int cyc = 0;\n")
    fh.write("  always #500 clk = ~clk;\n  assign c[0] = in;\n")
    fh.write("  for (genvar i = 0; i < N; ++i) begin : g\n")
    fh.write("    dflop u (.clk(clk), .d(c[i]), .q(c[i+1]));\n  end\n")
    fh.write("  always @(posedge clk) begin\n")
    fh.write("    hist.push_back(c[0]);\n")
    fh.write("    if (cyc >= N && c[N] !== hist[cyc-N]) $stop;\n")
    fh.write("    in <= ($urandom % 2) != 0;\n")
    fh.write("    cyc <= cyc + 1;\n")
    fh.write("    if (cyc == 2 * N) begin\n")
    fh.write("      $write(\"*-* All Finished *-*\\n\");\n      $finish;\n    end\n")
    fh.write("  end\nendmodule\n")

test.compile(verilator_flags2=['--binary', '--stats'])

test.execute()

test.file_grep(test.stats, r'Timing, NBA updates delayed without a coroutine\s+(\d+)', N)
test.file_grep(test.stats, r'Timing, suspendable processes\s+(\d+)', 1)

test.passes()
