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

# Not with the cases of t_timing_intra_assign_static, as a delay not constant needs
# '--sched-zero-delay'
test.compile(verilator_flags2=['--binary', '--stats', '--sched-zero-delay'])

test.execute()

# The clock, the delayed setting, the checker and the process with the delay not constant
test.file_grep(test.stats, r'Timing, suspendable processes\s+(\d+)', 4)

test.passes()
