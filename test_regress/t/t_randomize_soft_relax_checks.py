#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import re
import shutil

import vltest_bootstrap

test.scenarios('vlt')

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=['-CFLAGS -DVL_DEBUG'])

# The checks of the solver's log below follow z3's protocol of resource limits: their runs
# select z3, if installed; else the values are checked alone, with the solver configured
z3_solver = shutil.which('z3') is not None
z3_env = 'VERILATOR_SOLVER="z3 --in"' if z3_solver else ''

solver_log = test.obj_dir + "/solver.log"

test.execute(all_run_flags=['+verilator+solver+file+' + solver_log], run_env=z3_env)

# The softs are relaxed in chunks: the 3 solves of all 36 softs (4 dropped) and the size phase
# solve of 4 softs take fewer checks than one per soft, each in a scope, with z3, which takes
# every one in time; else fewer than one per soft
if z3_solver:
    test.file_grep_count(solver_log, r'^  \(push 1\)$', 83)
    test.file_grep_count(solver_log, r'^  \(check-sat\)$', 84)
else:
    with open(solver_log, encoding='utf-8') as fh:
        checks = len(re.findall(r'^  \(check-sat\)$', fh.read(), re.M))
    if checks >= 3 * 37 + 5:
        test.error("The softs are not relaxed in chunks: %d checks" % checks)

# The checks are counted in the solver's log, as the change they test saves only work.
# A satisfied relaxation check is not followed by an identical check, and its model is the one
# read, which the values the Verilog checks are of
test.file_grep_not(solver_log, r'^  \(check-sat\)\n< sat\n' +
                   r'(  \(set-option :reproducible-resource-limit 0\)\n)?  \(check-sat\)$')
if z3_solver:
    test.file_grep(solver_log, r'^< sat\n  \(set-option :reproducible-resource-limit 0\)\n'
                   r'  \(get-value ')

# With the solver's own sampling, the members in no constraint are tied to random values after
# the relaxation: the assertions changed, so the model is that of a check made again
sampled_log = test.obj_dir + "/solver_sampled.log"
test.execute(logfile=test.obj_dir + "/sim_sampled.log",
             all_run_flags=[
                 '+SAMPLED', '+verilator+rand+sampler+solver',
                 '+verilator+solver+file+' + sampled_log
             ],
             run_env=z3_env)
# Their checks, with assumptions, which z3 decides by its incremental solver at any level, are
# made in the relaxation's session, not built again, its scopes popped, as z3 keeps the limit
# set when a scope is pushed for every check in it, the softs kept asserted again in a scope
if z3_solver:
    test.file_grep(sampled_log, r'^< sat\n  \(set-option :reproducible-resource-limit 0\)\n' +
                   r'((?!  \(reset|  \(check)[^\n]*\n)*?  \(push 1\)\n'
                   r'((?!  \(reset|  \(check)[^\n]*\n)*?  \(declare-fun __Va0 ')
    test.file_grep(sampled_log, r'^  \(check-sat-assuming \([^)]*\)\)\n< sat\n  \(get-value ')

# A flat solve's check after a relaxation that dropped its soft is made first in a scope, by
# z3's incremental solver, under the usual limit; cut short (the tamper solver cuts the 2nd
# limited check), in the session built again from a (reset), also over a persistent base, at
# level 0, with no scope pushed, without a limit, by z3's other solver: each can take hundreds
# of times longer than the other on a check
persist = ['+verilator+solver+persist']
for flags, name, cut in (([], 'dropped', False), (persist, 'dropped_persist', False),
                         ([], 'dropped_cut', True), (persist, 'dropped_persist_cut', True)):
    dropped_log = test.obj_dir + '/solver_' + name + '.log'
    env = ('VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
           'TAMPER=cut_at TAMPER_CUTS=2') if cut else z3_env
    if cut and not z3_solver:
        continue
    test.execute(logfile=test.obj_dir + '/sim_' + name + '.log',
                 all_run_flags=['+DROPPED', '+verilator+solver+file+' + dropped_log] + flags,
                 run_env=env)
    if not z3_solver:
        continue
    if not cut:
        test.file_grep(dropped_log, r'^< unsat\n  \(pop 1\)\n'
                       r'  \(set-option :reproducible-resource-limit 0\)\n  \(push 1\)\n'
                       r'  \(set-option :reproducible-resource-limit [1-9]\d*\)\n'
                       r'  \(check-sat\)\n< sat$')
    else:
        test.file_grep(dropped_log, r'^  \(push 1\)\n'
                       r'  \(set-option :reproducible-resource-limit [1-9]\d*\)\n'
                       r'  \(check-sat\)\n< unknown\n(  (?!\(check)[^\n]*\n)*?  \(reset\)\n'
                       r'((?!  \(push|  \(check)[^\n]*\n)*  \(check-sat\)\n< sat$')

# z3 can answer unknown to a check, without a limit, of a scope it checked under one: no
# satisfied scope is checked again in place after the relaxation
lift_runs = (
    ([], 'lift'),
    (['+FACING'], 'lift_facing'),
    (['+SAMPLED', '+verilator+rand+sampler+solver'], 'lift_sampled'),
    (['+SIZES'], 'lift_sizes'),
    (['+PINS'], 'lift_pins'),
    (['+LSIZE'], 'lift_lsize'),
    (['+LFLAT'], 'lift_lflat'),
    (['+LPHASEDIST'], 'lift_lphasedist'),
    (['+LPHASEDIST', '+verilator+rand+sampler+solver'], 'lift_lphasedist_sampled'),
)
for flags, name in lift_runs if z3_solver else ():
    test.execute(logfile=test.obj_dir + '/sim_' + name + '.log',
                 all_run_flags=flags,
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 'TAMPER=lift_ignored')
    test.file_grep_not(test.obj_dir + '/sim_' + name + '.log', r'Solver returned unknown')
for flags, name in ((['+FACING'], 'facing'), (['+LSIZE'], 'lsize'), (['+LFLAT'], 'lflat'),
                    (['+LPHASEDIST'], 'lphasedist'),
                    (['+LPHASEDIST', '+verilator+rand+sampler+solver'], 'lphasedist_sampled')):
    test.execute(logfile=test.obj_dir + '/sim_' + name + '.log', all_run_flags=flags)

test.passes()
