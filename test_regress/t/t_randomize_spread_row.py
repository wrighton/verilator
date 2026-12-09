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

test.compile(verilator_flags2=['--stats'])

solver_log = test.obj_dir + '/solver.log'
test.execute(all_run_flags=['+verilator+solver+file+' + solver_log])

# One chain of each row, of the three classes
test.file_grep(test.stats, r'Optimizations, Randomize row-guarded spreading rows\s+(\d+)', 108)

# Each row is tied to its branch: about two checks a call, the solve and the spreading,
# not one or more a row
checks = test.file_contents(solver_log).count('(check-sat')
if checks > 900:
    test.error('Spreading took ' + str(checks) + ' solver checks, over 900')

# So of TwoInBranch alone, 2176 measured, with half again as margin, not 6000, one a row
two_log = test.obj_dir + '/solver_two.log'
test.execute(logfile=test.obj_dir + '/sim_two.log',
             all_run_flags=['+two', '+verilator+solver+file+' + two_log])
checks = test.file_contents(two_log).count('(check-sat')
if checks > 3264:
    test.error('Spreading TwoInBranch took ' + str(checks) + ' solver checks, over 3264')

# The arrays declared in base classes, alone
test.execute(logfile=test.obj_dir + '/sim_base.log', all_run_flags=['+base'])

test.passes()
