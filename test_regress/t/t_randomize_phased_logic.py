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

# A session of QF_BV, found by the first variable it declares
bv_session = r'^  \(set-logic QF_BV\)\n(?:  \(define-fun .*\n)*  \(declare-fun '

# Of few constraints, or a costly operation, each keeps QF_ABV, unprobed; of the two of many
# constraints, only the one with a product by a literal is probed, once
solver_log = test.obj_dir + '/solver.log'
test.execute(all_run_flags=['+verilator+solver+file+' + solver_log],
             run_env='VERILATOR_SOLVER="z3 -in"')
test.file_grep_count(solver_log, r'; phased logic probe', 1)
test.file_grep_not(solver_log, r'; phased logic QF_BV')
for name in ('small_a', 'soft_a', 'ord_x', 'sum_p', 'shift_a', 'lp_a', 'lb_a', 'lq_a', 'ls_a',
             'lw_a', 'lx_a', 'pp_a', 'pq_a'):
    test.file_grep_not(solver_log, bv_session + name + ' ')

test.passes()
