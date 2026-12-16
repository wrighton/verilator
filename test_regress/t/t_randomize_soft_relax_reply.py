#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import os
import shutil

import vltest_bootstrap

# The soft constraints' relaxation and the dists' draws, the tamper solver over z3 taking too
# long on some checks, or replying otherwise than z3
test.scenarios('vlt')

if not test.have_solver:
    test.skip("No constraint solver installed")
# The resource limit and the work the runtime sizes it from are z3's
if not shutil.which('z3'):
    test.skip("No z3 installed")

# VL_DEBUG adds the runtime's checks of its own state, which these paths also run
test.compile(verilator_flags2=['-CFLAGS -DVL_DEBUG'])

solver = 'VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" '
# The hard constraints of HeldWhole slow under every limit (see TAMPER_MATCH)
slow_whole = solver + "TAMPER=slow_match TAMPER_MATCH='#x00000e0e' TAMPER_WORK=100000000 "
spread_cut = r'Solver took too long spreading the solution'


def run(name, flags, env):
    """Run the model, its log named after name"""
    test.execute(logfile=test.obj_dir + '/sim_' + name + '.log', all_run_flags=flags, run_env=env)
    return test.obj_dir + '/sim_' + name + '.log'


# The constraints of the elements slow under every limit, once the sizes are chosen keeping the
# soft size of the inner arrays: the softs kept, also the one held while the sizes were chosen
log = run(
    'heldslow', ['+HELDSLOW'], solver + "TAMPER=slow_match TAMPER_WORK=100000000 " +
    "TAMPER_MATCH='#b1 (__Vbv (= (select __Vaa_elem_sizes #x00000000) #x00000003))'")
test.file_grep_count(log, r'%Warning', 1)
test.file_grep_count(log, spread_cut, 1)

# The values of the solution found with the hard constraints alone, asked with the array whole,
# which the solver rejects: asked again by element, after the rejection
whole_log = test.obj_dir + '/solver_heldwhole.log'
log = run(
    'heldwhole_elems', ['+HELDWHOLE', '+verilator+solver+file+' + whole_log],
    slow_whole + "TAMPER_GET_MATCH=' d idx)' " +
    "TAMPER_GET_REPLY='(error \"line 1 column 20: unsupported term\")'")
test.file_grep_count(log, r'%Warning', 1)
test.file_grep_count(log, spread_cut, 1)
test.file_grep_count(
    whole_log, r'  \(get-value \( __Vd_size a b d idx\)\)\n< \(error "line 1 column 20: '
    r'unsupported term"\)\n  \(get-value \( __Vd_size a b\(select d ', 2)

# Those values unreadable: each randomize() fails, warning of it
log = run(
    'heldwhole_bad', ['+HELDWHOLE', '+FAILS=2'], slow_whole + "TAMPER_GET_MATCH=' d idx)' " +
    "TAMPER_GET_REPLY='((__Vd_size #x00000064) (a #b0))'")
test.file_grep_count(log, r'Unable to parse solver.s response', 2)

# The solver dies when asked whether the soft holds in that solution: the first randomize()
# fails, warning of it, the next ones succeed
died = test.obj_dir + '/tamper_died.once'
if os.path.exists(died):
    os.unlink(died)
log = run(
    'heldwhole_died', ['+HELDWHOLE', '+FAILS=1', '+CALLS=3'],
    slow_whole + "TAMPER_GET_MATCH='(get-value ((__Vbv (= (bvxor a b)' " +
    "TAMPER_GET_DIE=1 TAMPER_ONCE=" + died)
test.file_grep_count(log, r'Solver died or replied unreadably', 1)

# Four dists, their first trials checked together cut short (status 3), then drawn one by one,
# the spreading after cut short (statuses 9 to 12), and the check of the draws in the session
# built again failing (the 8th status the tamper solver forwards): the values written stand,
# warned of as a spreading that failed
log = run('fourdist_failed', ['+FOURDIST'],
          solver + 'TAMPER_STATUSES=3,9,10,11,12 TAMPER=err_once TAMPER_AT=8')
test.file_grep_count(log, r'%Warning', 1)
test.file_grep_count(log, r'Solver failed while spreading the solution', 1)

test.passes()
