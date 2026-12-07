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
test.top_filename = "t/t_mailbox_wait_crowd.v"
# Quadratic if each waiter tests its condition at each time step, as when a condition may change a
# mailbox
test.timeout(60)

test.compile(verilator_flags2=["--binary", "--stats", "+define+T_SIDE"])

test.execute()

if test.vlt_all:
    test.file_grep(test.stats, r'Timing, std waits polled\s+(\d+)', 0)

test.passes()
