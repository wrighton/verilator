#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt_all')

test.compile(verilator_flags2=['--binary', '--stats'])

test.execute()

# No procedure is kept from being combinational; the blocking writes in clocked logic of the
# variables of clk_order are ordered before the commit, but not that of comb_cowriter, which
# combinational logic also writes
test.file_grep(test.stats, r'Active, always not combinational, writes NBA target\s+(\d+)', 0)
test.file_grep(test.stats, r'Optimizations, Active, always made combinational\s+(\d+)', 8)
test.file_grep(test.stats, r'NBA, variables with blocking writes ordered before commit\s+(\d+)', 9)

test.passes()
