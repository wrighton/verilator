#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import shutil
import vltest_bootstrap

test.scenarios('vlt')
test.top_filename = "t/t_randomize_spread_dist_items.v"

if not shutil.which('yices-smt2'):
    test.skip("No yices installed")

test.compile()

solver_log = test.obj_dir + '/solver.log'
test.execute(run_env='VERILATOR_SOLVER="yices-smt2 --incremental"',
             all_run_flags=['+verilator+solver+file+' + solver_log])

# The count depends on the solver: this bound is of yices
checks = test.file_contents(solver_log).count('(check-sat')
if checks > 18000:
    test.error('Spreading took ' + str(checks) + ' solver checks, over 18000')

test.passes()
