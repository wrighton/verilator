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

if test.have_dev_gcov:
    test.skip("Too slow with code coverage")

test.top_filename = f"{test.obj_dir}/in.v"

# Comments and identifiers that are each a single multi-megabyte token, alone and
# followed by a macro reference or an include and more text
length = 4 * 1024 * 1024
tail = "  // tail\n" * (length // 10)
with open(f"{test.obj_dir}/in.vh", "w", encoding="utf8") as f:
    f.write("  logic included;\n")
with open(test.top_filename, "w", encoding="utf8") as f:
    f.write("`define M logic expanded;\n")
    f.write("module t;\n")
    f.write("  // " + "c" * length + "\n")
    f.write("  logic " + "v" * length + ";\n")
    f.write("  // " + "d" * length + "\n")
    f.write("  `M\n")
    f.write(tail)
    f.write("  logic " + "w" * length + ";\n")
    f.write("`include \"in.vh\"\n")
    f.write(tail)
    f.write("endmodule\n")

test.timeout(10 if not test.have_dev_asan else 30)

test.lint(verilator_flags2=[f"-I{test.obj_dir}"])

test.passes()
