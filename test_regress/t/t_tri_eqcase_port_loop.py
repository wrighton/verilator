#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('simulator')
test.top_filename = f"{test.obj_dir}/t_tri_eqcase_port_loop.v"

# A loop of nets, each driven from two bits of the next, connected to an instance's input
# compared with z: following the drivers for the connection's enable must stay linear, where
# it once took time doubling with each net
N = 24
with open(test.top_filename, "w", encoding="utf8") as f:
    f.write("module lin (\n  input wire [1:0] i\n);\nendmodule\n")
    f.write("module mid;\n")
    for k in range(N + 1):
        f.write(f"  wire [1:0] n{k};\n")
    for k in range(N):
        f.write(f"  wire a{k} = n{k + 1}[0];\n")
        f.write(f"  wire b{k} = n{k + 1}[1];\n")
        f.write(f"  assign n{k} = {{a{k}, b{k}}};\n")
    f.write(f"  assign n{N} = {{n0[0], 1'b0}};\n")
    f.write("  lin u_lin (.i(n0));\nendmodule\n")
    f.write("module t;\n")
    f.write("  mid u ();\n")
    f.write("  initial begin\n")
    f.write("    #1;\n")
    f.write("    if (u.u_lin.i === 2'bzz) $stop;\n")
    f.write("    if (u.n0 !== 2'b00) $stop;\n")
    f.write("    $write(\"*-* All Finished *-*\\n\");\n")
    f.write("    $finish;\n")
    f.write("  end\n")
    f.write("endmodule\n")

test.compile(verilator_flags2=["--binary", "-Wno-UNOPTFLAT"])

test.execute()

test.passes()
