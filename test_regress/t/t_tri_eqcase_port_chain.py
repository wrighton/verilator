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
test.top_filename = f"{test.obj_dir}/t_tri_eqcase_port_chain.v"

# An input port connected through a long chain of nets assigned in turn from an inout port
N = 10000
with open(test.top_filename, "w", encoding="utf8") as f:
    f.write("module lin (input i);\nendmodule\n")
    f.write("module chain (inout io);\n  wire w0 = io;\n")
    for i in range(1, N):
        f.write(f"  wire w{i} = w{i - 1};\n")
    f.write(f"  lin u_lin (.i(w{N - 1}));\nendmodule\n")
    f.write("module t;\n")
    f.write("  logic en = 1'b0;\n")
    f.write("  wire n = en ? 1'b0 : 1'bz;\n")
    f.write("  chain u (.io(n));\n")
    f.write("  initial begin\n")
    f.write("    #1;\n")
    f.write("    if (u.u_lin.i !== 1'bz) $stop;\n")
    f.write("    en = 1'b1;\n")
    f.write("    #1;\n")
    f.write("    if (u.u_lin.i === 1'bz) $stop;\n")
    f.write("    $write(\"*-* All Finished *-*\\n\");\n")
    f.write("    $finish;\n")
    f.write("  end\n")
    f.write("endmodule\n")

test.compile(verilator_flags2=["--binary"])

test.execute()

test.passes()
