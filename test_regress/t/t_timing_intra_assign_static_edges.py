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

# A process sensitive to many edges, delaying many updates, as 'q <= #1 d': its sensitivity is
# classified once, not once per update
N = 2000

with open(test.top_filename, "w", encoding="utf8") as fh:
    fh.write("`timescale 1ns / 1ps\n")
    fh.write("module t (input bit [" + str(N - 1) + ":0] clk, input bit [" + str(N - 1) +
             ":0] d, output bit [" + str(N - 1) + ":0] q);\n")
    fh.write("  always @(" + " or ".join("posedge clk[" + str(i) + "]"
                                         for i in range(N)) + ") begin\n")
    for i in range(N):
        fh.write("    q[" + str(i) + "] <= #1 d[" + str(i) + "];\n")
    fh.write("  end\nendmodule\n")

test.compile(verilator_flags2=['--cc', '--timing', '--stats'],
             verilator_make_gmake=False,
             verilator_make_gcc=False)

# Once for its sensitivity, and once for that of the initial values
test.file_grep(test.stats, r'Timing, sensitivities classified\s+(\d+)', 2)
test.file_grep(test.stats, r'Timing, suspendable processes\s+(\d+)', 0)

test.passes()
