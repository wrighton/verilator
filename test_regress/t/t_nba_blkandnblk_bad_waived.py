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
test.top_filename = "t/t_nba_blkandnblk_bad.v"

# Waiving BLKANDNBLK builds such code as before
test.lint(verilator_flags2=[
    '--timing', '-Wno-MULTIDRIVEN', '-Wno-MULTITOP', '-Wno-BLKANDNBLK', '--stats', '-Wno-ALWNOWAIT'
])

# As before, no procedure writing such a variable is kept from being combinational, and the
# combinational blocking writes are not ordered before the commit; only blocking writes in
# clocked logic are
test.file_grep(test.stats, r'Active, always not combinational, writes NBA target\s+(\d+)', 0)
test.file_grep(test.stats, r'NBA, variables with blocking writes ordered before commit\s+(\d+)', 6)

test.passes()
