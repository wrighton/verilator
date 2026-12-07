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
if not shutil.which('z3'):
    test.skip("No z3 installed")

test.compile()

# The resource limit of each check of an enumeration of the sampler's cells with QF_BV
# (samplerBvLimit)
bounded = r'^  \(set-option :reproducible-resource-limit 2500000\)'

# With z3 as it is, whether a check is cut short depends on its version: the values replay
# (checked in the model) whichever way it goes, and the enumerations are bounded
solver_log = test.obj_dir + '/solver.log'
test.execute(all_run_flags=['+verilator+solver+file+' + solver_log],
             run_env='VERILATOR_SOLVER="z3 -in"')
test.file_grep(solver_log, bounded)

# Each first check under that limit cut short: every object reaching the sampler, three of
# the wide sum, two of the other sum and two of the bits, switches once, its values still
# replaying
solver_log = test.obj_dir + '/solver_cut.log'
test.execute(all_run_flags=['+verilator+solver+file+' + solver_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=unknown_limited TAMPER_LIMIT=2500000')
test.file_grep_count(solver_log, bounded, 7)
test.file_grep_count(solver_log, r'; sampler logic QF_ABV', 7)

# Another solver is not bounded
if shutil.which('cvc5'):
    solver_log = test.obj_dir + '/solver_cvc5.log'
    test.execute(all_run_flags=['+verilator+solver+file+' + solver_log],
                 run_env='VERILATOR_SOLVER="cvc5 --incremental"')
    test.file_grep_not(solver_log, r'; sampler logic')

test.passes()
