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
    test.skip('No constraint solver installed')

test.compile(verilator_flags2=['--binary'])

test.execute()


def run(name, flags, env=''):
    """Run with flags, and return the commands of the solver that gives the values"""
    solver_log = f'{test.obj_dir}/solver_{name}.log'
    test.execute(logfile=f'{test.obj_dir}/sim_{name}.log',
                 all_run_flags=[*flags, '+verilator+solver+file+' + solver_log],
                 run_env=env)
    return re.sub(r'^#.*\n', '', test.file_contents(solver_log), flags=re.MULTILINE)


def checks(log):
    """The count of solver checks of a log"""
    return len(re.findall(r'^\s*\(check-sat', log, re.MULTILINE))


# The randomization cost grows linearly with the elements: the calls after the first draw, past
# the first of each array, only those of c and e by weight, about one solver check each
for elements in (100, 200):
    count = checks(run(elements, ['+each', f'+elements={elements}']))
    if count > 45 * elements + 2000:
        test.error(f'{count} solver checks for {elements} elements of each array')

# The elements are tested for fixed values by a second solver. A test it cuts short leaves
# those of an array drawn by weight, and one it answers with an error those of all after it
tamper = f'VERILATOR_SOLVER="{test.t_dir}/randomize_solver_tamper.py" TAMPER_SIDE=1'
fewest = checks(run('fixed', ['+each', '+elements=60']))
for mode, more in (('unknown_once', 100), ('err_once', 1000)):
    count = checks(run(mode, ['+each', '+elements=60'], f'{tamper} TAMPER={mode} TAMPER_AT=1'))
    if count < fewest + more:
        test.error(f'{count} solver checks with {mode}, {fewest} without')

# Objects randomized once are tested only if of many elements, of which few are then drawn
once = f'{test.obj_dir}/once_asked'
few = checks(
    run('once_100', ['+once', '+elements=100'],
        f'{tamper} TAMPER=err_once TAMPER_AT=1 TAMPER_ONCE={once}'))
if os.path.exists(once):
    test.error('The elements of an object randomized once were tested')
many = checks(run('once_520', ['+once', '+elements=520']))
if many > few:
    test.error(f'{many} solver checks for 520 elements, {few} for 100')

# With no element fixed, the values are drawn as without the test, made only of a, as the draws of
# b show its elements free, and from the second call of an object: once for the calls of the same
# constraints of two objects, and of 12 calls whose state changes by the second and the seventh,
# as those in vain pause it for the next 4 and then 8, and by another object's call
for name, flags, times in (('sparse', ['+sparse'], 1), ('state', ['+sparse', '+state'], 3)):
    drawn = run(name, flags)
    for at in (times, times + 1):
        once = f'{test.obj_dir}/{name}_asked_{at}'
        if run(f'{name}_{at}', flags,
               f'{tamper} TAMPER=err_once TAMPER_AT={at} TAMPER_ONCE={once}') != drawn:
            test.error('The test for fixed values changed the draws')
        if os.path.exists(once) != (at == times):
            test.error(f'{name}: the tests for fixed values were not {times}')

run('paused', ['+paused'])

test.passes()
