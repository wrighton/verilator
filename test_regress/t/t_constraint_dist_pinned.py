#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import os
import re

import vltest_bootstrap

test.scenarios('vlt')

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=['-fno-constraint-fast'])


def checks(solver_log):
    """The plain checks the runtime sent"""
    count = 0
    with open(solver_log, encoding="utf8") as fh:
        for line in fh:
            if line.split() == ["(check-sat)"]:
                count += 1
    return count


def or_results(solver_log):
    """The status of each check of a disjunction of softs, by randomize() call making one"""
    with open(solver_log, encoding="utf8") as fh:
        calls = fh.read().split("\n  (reset)\n")
    pattern = r'^  \(assert \(or false .*\n  \(check-sat\)\n< (\w+)$'
    results = [re.findall(pattern, call, re.M) for call in calls]
    return [statuses for statuses in results if statuses]


def run(name, tamper, flags=()):
    """Run the simulation with the solver's replies tampered, returning its solver log"""
    solver_log = test.obj_dir + '/solver_' + name + '.log'
    test.execute(logfile=test.obj_dir + '/sim_' + name + '.log',
                 all_run_flags=['+verilator+solver+file+' + solver_log, *flags],
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 'TAMPER=' + tamper)
    return solver_log


# Dists of elements the constraints pin take a few checks a call; softs that conflict are
# dropped at once, rather than each in checks of its own, also with values written as
# indexed literals, (_ bv1 1)
for tamper, flags in (('none', []), ('bv_literals', ['+class=mixed'])):
    count = checks(run(tamper, tamper, flags))
    if not 0 < count <= 60:
        test.error("With " + tamper + ", the solver log has " + str(count) + " checks")

# A check of them that is unknown drops none, and the relaxation goes on as before
test.file_grep(run('unknown_or', 'unknown_or', ['+class=mixed']),
               r'^  \(assert \(or false .*\n  \(check-sat\)\n< unknown$')

# An error answering their values drops none either, and is warned of as such
run('err_reply', 'err_reply TAMPER_AT=1', ['+class=mixed'])
test.file_grep(test.obj_dir + '/sim_err_reply.log',
               r'Solver answered the values of soft constraints with an error')
test.file_grep_not(test.obj_dir + '/sim_err_reply.log', r'returns 0')

# A reply not read whole leaves the solver out of step: the call returns 0, the solver is
# given nothing more, and the next calls start another one
latch = test.obj_dir + '/garbage_values.latch'
if os.path.exists(latch):
    os.unlink(latch)
solver_log = run('garbage_values', 'garbage_values TAMPER_AT=1 TAMPER_ONCE="' + latch + '"',
                 ['+first_result=0', '+class=mixed'])
test.file_grep(test.obj_dir + '/sim_garbage_values.log', r'Solver died or replied unreadably')
test.file_grep(solver_log, r'^< junk\n(?:< .*\n)*# Open: ')

# Free picks that can hold are set aside by checks, before those of 1 are dropped by the last
solver_log = run('mixed', 'none', ['+class=mixed'])
mixed = or_results(solver_log)
if len(mixed) != 3 or any(statuses[-1:] != ['unsat'] or set(statuses[:-1]) != {'sat'}
                          for statuses in mixed):
    test.error("Mixed softs are not set aside, then dropped: " + str(mixed))
if checks(solver_log) > 40:
    test.error("Mixed softs take " + str(checks(solver_log)) + " checks")
# The softs left after those dropped are relaxed afresh, those that hold kept
solver_log = run('boundary', 'none', ['+class=boundary'])
if checks(solver_log) > 80:
    test.error("Boundary softs take " + str(checks(solver_log)) + " checks")
# A check whose model is read as satisfying none of them stops the attempt
latch = test.obj_dir + '/false_values.latch'
if os.path.exists(latch):
    os.unlink(latch)
false = or_results(
    run('false_values', 'false_values TAMPER_ONCE="' + latch + '"', ['+class=mixed']))
if not os.path.exists(latch) or not false or false[0] != ['sat']:
    test.error("Values read false do not stop the attempt: " + str(false))
# So, before the last check allowed, do checks finding many of them can hold, so the
# relaxation goes on as before
free = or_results(run('free', 'none', ['+class=free']))
if len(free) != 3 or any(set(statuses) != {'sat'} or len(statuses) >= 16 for statuses in free):
    test.error("Free softs are not left to the relaxation: " + str(free))

test.passes()
