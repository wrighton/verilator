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

# Without an assertion, finding which variables are of values not known before the simulation
# does not run
SIZE = 1000

test.top_filename = f"{test.obj_dir}/t_chain.v"
with open(test.top_filename, "w", encoding="utf8") as f:
    f.write("module t(input logic a, output logic y);\n")
    f.write("  wire w0 = a;\n")
    for i in range(1, SIZE):
        f.write(f"  wire w{i} = w{i - 1};\n")
    f.write(f"  assign y = w{SIZE - 1};\n")
    f.write("endmodule\n")

test.compile(verilator_flags2=["--stats"], make_main=False, verilator_make_gmake=False)

test.file_grep(test.stats, r'Assertions, NFA free variable visits\s+(\d+)', 0)

test.passes()
