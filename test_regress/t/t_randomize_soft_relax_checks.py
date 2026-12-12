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

test.compile()

solver_log = test.obj_dir + "/solver.log"

test.execute(all_run_flags=['+verilator+solver+file+' + solver_log])

# The softs are relaxed in chunks: the 3 solves of all 36 softs (4 dropped) and the size phase
# solve of 4 softs take fewer checks than one per soft, each in a scope
test.file_grep_count(solver_log, r'^  \(push 1\)$', 82)
test.file_grep_count(solver_log, r'^  \(check-sat\)$', 84)


# The checks are counted in the solver's log, as the change they test saves only work.
# A satisfied relaxation check is not followed by an identical check, and its model is the one
# read, which the values the Verilog checks are of
test.file_grep_not(solver_log, r'^  \(check-sat\)\n< sat\n  \(check-sat\)$')

# With the solver's own sampling, the members in no constraint are tied to random values after
# the relaxation: the assertions changed, so the model is that of a check made again
sampled_log = test.obj_dir + "/solver_sampled.log"
test.execute(logfile=test.obj_dir + "/sim_sampled.log",
             all_run_flags=[
                 '+SAMPLED', '+verilator+rand+sampler+solver',
                 '+verilator+solver+file+' + sampled_log
             ])
test.file_grep(sampled_log, r'^  \(check-sat\)\n< sat\n  \(declare-fun __Va0 ')
test.file_grep(sampled_log, r'^  \(check-sat-assuming \([^)]*\)\)\n< sat\n  \(get-value ')

test.passes()
