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
test.top_filename = 't/t_randomize_spread_row_dist.v'

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=['--stats', '--protect-ids', '--protect-key SECRET_KEY'])

solver_log = test.obj_dir + '/solver.log'
test.execute(all_run_flags=['+verilator+solver+file+' + solver_log])

# One chain of each row, its selector drawn by its dist, found by its protected name
test.file_grep(test.stats, r'Optimizations, Randomize row-guarded spreading rows\s+(\d+)', 80)

# Each row is tied to its branch: about five checks a call, not one or more a row
checks = test.file_contents(solver_log).count('(check-sat')
if checks > 1400:
    test.error('Spreading took ' + str(checks) + ' solver checks, over 1400')

test.passes()
