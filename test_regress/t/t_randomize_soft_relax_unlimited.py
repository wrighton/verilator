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

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile()

test.execute()

# A solver that does not take the resource limit: the relaxation runs without one, and the soft
# constraint it kept is asserted again when the session is built again
if shutil.which('z3'):
    solver_log = test.obj_dir + '/solver_unlimited.log'
    test.execute(logfile=test.obj_dir + '/sim_unlimited.log',
                 all_run_flags=['+verilator+solver+file+' + solver_log],
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 'TAMPER=limit_unsupported')
    test.file_grep_not(solver_log, r'reproducible-resource-limit [1-9]')

test.passes()
