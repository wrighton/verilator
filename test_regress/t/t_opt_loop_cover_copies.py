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

test.compile(verilator_flags2=["--binary", "--stats", "-Wno-LATCH"])

if test.vlt_all:
    # a_read, a, b, c and e
    test.file_grep(test.stats, r'Optimizations, Loop-covered assignments removed\s+(\d+)', 5)
    # Each process twice, not for each loop
    test.file_grep(test.stats, r'Optimizations, Loop-covered assignment process walks\s+(\d+)', 6)

test.execute()

test.passes()
