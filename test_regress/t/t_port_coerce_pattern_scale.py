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

LANES = 500

# Patterns in many modules, each of an input port connected to a net that many instances read,
# and a force of that net
test.top_filename = f"{test.obj_dir}/t_port_coerce_pattern_scale.v"
with open(test.top_filename, "w", encoding="utf8") as fh:
    fh.write("interface probe (input wire p);\nendinterface\n")
    fh.write("interface driver (output wire [1:0] p);\n  assign p = 2'b10;\nendinterface\n")
    fh.write("module sink (input wire [1:0] p);\nendmodule\n")
    fh.write("bind sink driver driver (.p(p));\n")
    fh.write("typedef struct packed {\n  logic a;\n  logic b;\n} ab_t;\n")
    for k in range(LANES):
        fh.write(f"module lane{k} (input wire q, output wire a);\n")
        fh.write("  sink s (.p(ab_t'{q, a}));\nendmodule\n")
    fh.write(f"module t (input wire src, output wire [{LANES - 1}:0] a);\n")
    fh.write("  probe shared (.p(src));\n")
    fh.write("  sink value_only (.p(2'b00));\n")
    fh.write("  initial force src = 1'b1;\n")
    for k in range(LANES):
        fh.write(f"  probe probe{k} (.p(src));\n")
        fh.write(f"  lane{k} lane{k} (.q(shared.p), .a(a[{k}]));\n")
    fh.write("endmodule\n")

test.compile(verilator_flags2=["--stats"], make_main=False, verilator_make_gmake=False)

# A few steps for each connection, and for each variable connected to the forced one; a walk of
# the connections for each pattern would take about LANES steps each here
steps = int(test.file_grep(test.stats, r'Width, Typed pattern force steps\s+(\d+)')[0])
if steps > 16 * LANES:
    test.error("Forces of typed patterns went quadratic in their fan-out: " +
               f"{steps} steps for {LANES} patterns")

test.passes()
