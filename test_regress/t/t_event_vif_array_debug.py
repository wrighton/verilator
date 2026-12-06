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
# The debug output says why each wait through an array of handles is not on the wait list of
# its event

test.compile(verilator_flags2=["--binary", "--debugi-V3Timing", "4"])

test.file_grep(test.compile_log_filename, r"Polled, not through variables, wait at \S+:35:")
test.file_grep(test.compile_log_filename, r"Polled, not through variables, wait at \S+:41:")
test.file_grep(
    test.compile_log_filename,
    r"Polled, 'm_nba' written other than as a whole by a blocking assignment at \S+, wait at")
test.file_grep(test.compile_log_filename,
               r"Polled, an element selected by an untracked index, wait at \S+:53:")
test.file_grep(test.compile_log_filename,
               r"Polled, an element selected by an untracked index, wait at \S+:66:")

test.file_grep(test.compile_log_filename,
               r"Polled, a chain of more than 16 handles, wait at \S+:60:")

test.passes()
