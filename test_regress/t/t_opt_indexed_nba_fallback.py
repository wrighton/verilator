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
test.sim_time = 3000

test.compile(verilator_flags2=['--assert', '--stats', '-findexed-nba'])

test.execute()

# Only the banks marked 'Folded' are folded
test.file_grep(test.stats, r'Optimizations, Active, indexed NBA lanes\s+(\d+)', 448)

test.passes()
