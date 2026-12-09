#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import os

import vltest_bootstrap

test.scenarios('vlt')

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile()


def run(mode):
    solver_log = test.obj_dir + '/solver_' + mode + '.log'
    # Written only if the solver runs
    test.unlink_ok(solver_log)
    test.execute(logfile=test.obj_dir + '/sim_' + mode + '.log',
                 all_run_flags=[
                     '+mode=' + mode, '+verilator+seed+1', '+verilator+solver+file+' + solver_log
                 ])
    return solver_log


# No constraint in force: no solver check
for mode in ('free', 'off', 'frozen'):
    solver_log = run(mode)
    if os.path.exists(solver_log) and test.file_contents(solver_log).count('(check-sat'):
        test.error(mode + ': solver checks, expected none')
# Each kind of constraint in force, an element of rand_mode off, an enum wider than 32 bits
for mode in ('sibling', 'elemmode', 'hard', 'soft', 'unique', 'dist', 'order', 'with', 'randc',
             'wide', 'size'):
    run(mode)

test.passes()
