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
test.top_filename = 't/t_constraint_dist_soft_fixed.v'

if not test.have_solver:
    test.skip('No constraint solver installed')

# Every dist drawn against the solver
test.compile(verilator_flags2=['--binary', '-fno-constraint-fast'])

test.execute(all_run_flags=['+witness'])

# In the second call, the first trial of all the dists, the draw of y, and the check of the draws after it cut
# short: x keeps the value drawn
solver_log = test.obj_dir + '/solver_cut.log'
test.execute(logfile=test.obj_dir + '/sim_cut.log',
             all_run_flags=['+witness', '+verilator+solver+file+' + solver_log],
             run_env=f'VERILATOR_SOLVER="{test.t_dir}/randomize_solver_tamper.py" ' +
             'TAMPER_SIDE=0 TAMPER=cut_at TAMPER_CUTS=330,476,477')
test.file_grep(solver_log,
               r'\(= y #b\d+\)\)\)\n  \(check-sat-assuming \(__Vdist\d+\)\)\n< unknown\n')

test.passes()
