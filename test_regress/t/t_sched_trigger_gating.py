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

if not test.have_solver:
    test.skip("No constraint solver installed")

# With --debug-check, as the driver passes, the triggers not computed are computed anyway for
# checking that none is set
test.compile(verilator_flags2=['--binary', '--stats', test.pli_filename])

test.execute()

test.file_grep(test.stats, r"Scheduling, 'act' gated sense triggers\s+(\d+)", 270)
test.file_grep(test.stats, r"Scheduling, 'act' gated trigger shared flags\s+(\d+)", 2)
test.file_grep(test.stats, r"Scheduling, 'act' ungated sense triggers, escapes\s+(\d+)", 4)
test.file_grep(test.stats,
               r"Scheduling, 'act' ungated sense triggers, not a change or edge\s+(\d+)", 4)
test.file_grep(test.stats, r"Scheduling, 'act' ungated sense triggers, public\s+(\d+)", 1)
test.file_grep(test.stats, r"Scheduling, 'act' ungated sense triggers, real\s+(\d+)", 1)
test.file_grep(test.stats,
               r"Scheduling, 'act' ungated sense triggers, reads a class member\s+(\d+)", 1)
for node in ['CEXPR', 'CMETHODHARD', 'EXPRSTMT', 'SSCANF']:
    test.file_grep(test.stats, r"Scheduling, 'act' ungated sense triggers, reads " + node + r"\s+(\d+)",
                   1)
test.file_grep(test.stats, r"Scheduling, 'act' gated virtual interface trigger groups\s+(\d+)", 1)

test.passes()
