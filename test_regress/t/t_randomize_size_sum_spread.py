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

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=['--binary'])

test.execute()

# Of SizesRanged, q's trials are of the range the solve keeping sizes leaves it, 0 to 7, not
# of its constraint's: 10401 checks measured, with 1.3x as margin (of its constraint's, 18202)
solver_log = test.obj_dir + '/solver_ranged.log'
test.execute(logfile=test.obj_dir + '/sim_ranged.log',
             all_run_flags=['+ranged', '+verilator+solver+file+' + solver_log])
checks = test.file_contents(solver_log).count('(check-sat')
if checks > 13500:
    test.error('SizesRanged took ' + str(checks) + ' solver checks, over 13500')

test.passes()
