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

test.scenarios('simulator')

if not test.have_solver:
    test.skip("No constraint solver installed")
if not shutil.which('z3'):
    test.skip("No z3 installed")

test.compile(verilator_flags2=['-CFLAGS -DVL_DEBUG'])

solver_log = test.obj_dir + "/solver.log"

# The resource limit of a check is in z3's units. The tamper solver takes the limit back at each
# (reset), as SMT-LIB has a solver do, and answers a check the runtime limited but the (reset)
# left unlimited with an error, which randomize() warns of.
test.execute(run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=strict_limit TAMPER_AT=0',
             all_run_flags=['+verilator+solver+file+' + solver_log])
test.file_grep_not(test.run_log_filename, r'Warning')

# A spreading check was cut short, and the solution found again in a fresh session
test.file_grep(solver_log, r'^< unknown\n(  [^\n]*\n|< [^\n]*\n)*?  \(reset\)\n')
# A check without a limit never answers unknown
limit = 0
with open(solver_log, encoding="utf8") as fh:
    for line in fh:
        line = line.rstrip('\n')
        if line.startswith('  (set-option :reproducible-resource-limit '):
            limit = int(line.split()[-1].rstrip(')'))
        elif line.startswith('  (reset)'):
            limit = 0
        elif line == '< unknown' and not limit:
            test.error("A check without a limit answered unknown")

# On a few elements, the spreading cut short with none kept (the tamper solver cuts the checks
# of the spreading's literals), the check made again in place too, and the check of the random
# hashes in the fresh session: the solve without them, after a (reset) again, is limited too
hashed_log = test.obj_dir + '/solver_hashed.log'
test.execute(logfile=test.obj_dir + '/sim_hashed.log',
             all_run_flags=['+HASHED_CUT', '+verilator+solver+file+' + hashed_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=strict_limit TAMPER_AT=0 TAMPER_MATCH='(= __Va0 |(bvxor ((_ extract'")
test.file_grep_not(test.obj_dir + '/sim_hashed.log', r'Warning')
test.file_grep(hashed_log, r'  \(check-sat-assuming \(\)\)\n< unknown\n(  [^\n]*\n)*?  \(reset\)\n'
               r'(  [^\n]*\n)*?  \(assert \(= #b[01] \(bvxor [^\n]*\n(  [^\n]*\n|< [^\n]*\n)*?'
               r'  \(check-sat\)\n< unknown\n(  [^\n]*\n)*?  \(reset\)\n(  [^\n]*\n)*?'
               r'  \(check-sat-assuming \(\)\)\n< sat$')

# A space too large for UniGen2 to enumerate its cells: its samples are moved toward a uniform
# draw, and its chain of guards spread again, in transactions of their own, each limited, as
# the runtime checks with VL_DEBUG, and a check answered unknown leaves the values found; with
# every limited check unknown, they stand not spread, warned of once
for tamper in ('none', 'strict_limit', 'unknown_limited'):
    logfile = test.obj_dir + '/sim_large_' + tamper + '.log'
    test.execute(logfile=logfile,
                 all_run_flags=['+LARGE'],
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 'TAMPER=' + tamper + ' TAMPER_AT=0')
    test.file_grep_count(logfile, r'Warning', 1 if tamper == 'unknown_limited' else 0)
    test.file_grep_count(logfile, r'Solver took too long spreading the solution',
                         1 if tamper == 'unknown_limited' else 0)
# Four dists, their first trials checked together cut short (status 3), then drawn one by one,
# the values written before the draws of the 1st, 2nd and 3rd: the draw of the 4th (status 7)
# and the check of the session built again (status 8) cut short, the draws of the 3rd, never
# written, and the 4th are warned of
test.execute(logfile=test.obj_dir + '/sim_fourdist.log',
             all_run_flags=['+FOURDIST'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER_STATUSES=3,7,8')
test.file_grep_count(test.obj_dir + '/sim_fourdist.log', r'Solver took too long drawing this dist',
                     2)
# The same with only the draw of the 4th cut short (status 7), the check of the draws in the
# session built again satisfied: only the 4th is warned of
test.execute(logfile=test.obj_dir + '/sim_fourdist_last.log',
             all_run_flags=['+FOURDIST'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER_STATUSES=3,7')
test.file_grep_count(test.obj_dir + '/sim_fourdist_last.log',
                     r'Solver took too long drawing this dist', 1)

# The same with the draws made, the spreading cut short after it, and the check of the draws in
# the session built again (statuses 9 to 13): the values of the first two, written before the
# 3rd was drawn, stand, and only the last two are warned of
test.execute(logfile=test.obj_dir + '/sim_fourdist_after.log',
             all_run_flags=['+FOURDIST'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER_STATUSES=3,9,10,11,12,13')
test.file_grep_count(test.obj_dir + '/sim_fourdist_after.log',
                     r'Solver took too long drawing this dist', 2)

# Hard constraints slow under every limit: the spreading, the check made again in place and the
# solve again in a fresh session cut short, the solution found stands, all its values, warned of
# once for two objects of the class, called plainly and with an inline constraint; with objects
# of constraints of their own, their values hold; with a dist (its draws satisfied, the
# spreading cut short), its weighted draw is kept
slow_env = ('VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
            "TAMPER=slow_match TAMPER_MATCH='#x00000e0e' TAMPER_WORK=100000000")
for flag, env in (('SPREADCUT', slow_env), ('NESTEDCUT', slow_env),
                  ('DISTFREE', 'VERILATOR_SOLVER="' + test.t_dir +
                   '/randomize_solver_tamper.py" TAMPER_STATUSES=5,6,7,8')):
    test.execute(logfile=test.obj_dir + '/sim_' + flag.lower() + '.log',
                 all_run_flags=['+' + flag],
                 run_env=env)
    test.file_grep_count(test.obj_dir + '/sim_' + flag.lower() + '.log',
                         r'Solver took too long spreading the solution', 1)

# Sizes over the array limit in the first model (the tamper solver answers 1024), solved again
# within it, the sum drawn first again: the solution found again after the spreading is cut
# short asserts only that second draw of the sum, not the first too, which would conflict
stale_log = test.obj_dir + '/solver_stale.log'
test.execute(logfile=test.obj_dir + '/sim_stale.log',
             all_run_flags=['+STALE', '+verilator+rand+array+max+9',
                            '+verilator+solver+file+' + stale_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_SIZES_OVER='__Vu_size|__Vv_size=#x00000400'")
test.file_grep(stale_log, r'^< unknown\n  \(check-sat-assuming \(\)\)\n< unknown\n  \(reset\)\n'
               r'((?!  \(check)[^\n]*\n)*  \(check-sat\)\n< sat$')

# 64 dists whose first trials, checked together, are cut short (the 3rd status), so drawn one
# by one: the model is read before the draws 0, 1, 2, 4 ... 32 only, not before each, and once
# at the end: at most log2(64) + 3 reads after the cut
mass_log = test.obj_dir + '/solver_mass.log'
test.execute(logfile=test.obj_dir + '/sim_mass.log',
             all_run_flags=['+MASS', '+verilator+solver+file+' + mass_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=unknown_once TAMPER_AT=3')
with open(mass_log, encoding='utf-8') as fh:
    after_cut = fh.read().split('\n< unknown\n', 1)[-1]
reads = len(re.findall(r'^  \(get-value ', after_cut, re.M))
if reads > 9:
    test.error("Models read drawing 64 dists one by one: %d, more than 9" % reads)

# A dist picked ahead of the solve keeps its pick in the session built again when the draw of
# another, after the solve, is cut short
test.execute(logfile=test.obj_dir + '/sim_mixpick.log',
             all_run_flags=['+MIXPICK'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_MATCH='(= (bvxor a'")

# And with the solver as it is, checking the behaviour only
test.execute(logfile=test.obj_dir + '/sim_large_plain.log', all_run_flags=['+LARGE'])
test.file_grep_not(test.obj_dir + '/sim_large_plain.log', r'Warning')

test.passes()
