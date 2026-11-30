#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vltmt')
test.top_filename = "t/t_opt_dispatch_skip.v"

# The summaries are taken before the MTasks run, and only read by them
test.enable_tsan()

test.compile(verilator_flags2=['--binary', '--stats', '-fdispatch-skip'], threads=4)

test.execute()

# Tests are grouped within the MTasks
test.file_grep(test.stats, r'Scheduling, dispatch skip, \'nba\' groups\s+(\d+)', 36)

test.passes()
