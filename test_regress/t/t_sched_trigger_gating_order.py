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

# Without --debug-check, as models are normally built, against the order without gating
test.compile(verilator_flags2=['--binary', '--stats', '--no-debug-check'])

test.execute(expect_filename=test.golden_filename)

test.file_grep(test.stats, r"Scheduling, 'act' gated sense triggers\s+(\d+)", 12)
test.file_grep(test.stats, r"Scheduling, 'act' gated virtual interface trigger groups\s+(\d+)", 2)
test.file_grep(test.stats, r"Scheduling, 'act' gated trigger mark functions\s+(\d+)", 9)

test.passes()
