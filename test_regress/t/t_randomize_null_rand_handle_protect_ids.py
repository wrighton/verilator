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
test.top_filename = "t/t_randomize_null_rand_handle.v"

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=["--protect-ids", "--protect-key SECRET_KEY"])

test.execute()

# The warning names the member read through the null handle by its protected name
test.file_grep(test.run_log_filename, r"a member of a null handle")
test.file_grep_not(test.run_log_filename, r"'a\.x'")
test.file_grep_not(test.run_log_filename, r"'s\.st'")

test.passes()
