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

test.compile(verilator_flags2=["--stats"])

# Drivers sharing variables: of each net, all but as many as its drivers overlapping at one bit,
# 64 of the 65 per bit, 42 of the 44 overlapping fields, 14 of the chain's 16, 7 of the 8 with
# called enables, 7 of the 8 of each of the two other ranges, and 1 of the 2 beside one partly
# out of range
if test.vlt_all:
    test.file_grep(test.stats, r'Tristate, Select drivers sharing variables\s+(\d+)', 142)

test.execute()

test.passes()
