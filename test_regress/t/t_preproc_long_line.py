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

# A single source line many megabytes long
length = 64 * 1024 * 1024
with open(test.top_filename, "w", encoding="utf8") as f:
    f.write("module t;\n")
    f.write("  // " + "c" * length + "\n")
    f.write("endmodule\n")

test.timeout(10 if not test.have_dev_asan else 30)

test.lint()

test.passes()
