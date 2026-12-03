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

# Every array of the class whose selector is drawn, and of the others, declared element by
# element; one chain of each row of each class
test.file_grep(test.stats, r'Randomize, scalarized arrays\s+(\d+)', 6)
test.file_grep(test.stats, r'Optimizations, Randomize row-guarded spreading rows\s+(\d+)', 24)

# Each row is tied to its branch: about three checks a call, not one or more a row
checks = test.file_contents(solver_log).count('(check-sat')
if checks > 600:
    test.error('Spreading took ' + str(checks) + ' solver checks, over 600')

test.passes()
