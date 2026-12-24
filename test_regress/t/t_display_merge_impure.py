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

test.compile(verilator_flags2=['--stats'])

test.execute(expect_filename=test.golden_filename)

# Only the displays of pure arguments are merged, whatever the order the C++ compiler evaluates
# arguments in: of this test's displays, only the last two are, and the two after one whose
# '$sformatf' with a call is evaluated before it
if test.vlt_all:
    test.file_grep(test.stats, r'Node count, DISPLAY \s+ 29 \s+ 29 \s+ 29 \s+ 26')

test.passes()
