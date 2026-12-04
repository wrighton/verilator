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

test.compile(verilator_flags2=['--binary', '--assert', '--stats', '--coverage-user'])

test.execute()

# Actions on one tick, and at the end of simulation, run in no particular order
test.files_identical_sorted(test.run_log_filename, test.golden_filename, is_logfile=True)

# One process for each clock of the same name in a generate block or module, none for an event
test.file_grep(test.stats, r'Assertions, s_until last tick processes\s+(\d+)', 6)

test.passes()
