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

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=["--binary", "--protect-ids", "--protect-key SECRET_KEY"])

test.execute()

# The size checks name no array, all named secret_*, nor the source file
for filename in test.glob_some(test.obj_dir + "/*.cpp"):
    test.file_grep_not(filename, r'array_size_ok\(.*secret_')
    test.file_grep_not(filename, r'array_size_ok\(.*' + test.name + r'\.v')

test.passes()
