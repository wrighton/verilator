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

# The chains on drawn selectors, two of one
test.file_grep(test.stats,
               r'Optimizations, Randomize guarded spreading of drawn selectors\s+(\d+)', 4)

# Each branch's elements are tied to its ranges: a few checks a call, not one or more an
# element. The count depends on the solver; this bound is of the default one.
checks = test.file_contents(solver_log).count('(check-sat')
if checks > 16000:
    test.error('Spreading took ' + str(checks) + ' solver checks, over 16000')

test.passes()
