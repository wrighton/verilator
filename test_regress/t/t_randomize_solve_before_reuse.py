#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import re

import vltest_bootstrap

test.scenarios('vlt')

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=['--stats'])


# tamper: the answer the tamper solver changes, (its index, how), if any; expect: the count of
# regexp in the solver log, or the (least, most) of a count that depends on the values drawn
def run(name, expect, flags=None, tamper=None, regexp=r'\(set-logic '):
    solver_log = test.obj_dir + '/solver_' + name + '.log'
    env = ''
    if tamper:
        env = ('VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' + 'TAMPER=' +
               tamper[1] + ' TAMPER_AT=' + str(tamper[0]))
    test.execute(logfile=test.obj_dir + '/sim_' + name + '.log',
                 all_run_flags=['+verilator+solver+file+' + solver_log] + (flags or []),
                 run_env=env)
    if isinstance(expect, int):
        test.file_grep_count(solver_log, regexp, expect)
        return
    with open(solver_log, 'r', encoding='utf8') as fh:
        count = len(re.findall(regexp, fh.read()))
    if not expect[0] <= count <= expect[1]:
        test.error(
            f"{solver_log}: {count} matches of {regexp}, expected {expect[0]} to {expect[1]}")


# Each of the 50 calls of three phases sets the logic once, after the session's opening check
run('keep', 1 + 50)

# Status 4 answers the first call's first trial, after the opening check, the soft check
# and the base's check. Unknown leaves that phase to be solved in a scope of the kept base,
# not in a base built again, so no more bases are built
run('unknown_trial', 1 + 50, tamper=(4, 'unknown_once'))

# Unknown also for the check in that scope rebuilds that phase, and the next phase builds a
# fresh base
run('unknown_scope', 1 + 50 + 2, tamper=(4, 'unknown_twice'))

# The solver sampler seeds each phase, so every phase builds its base
run('sampler', 1 + 50 * 3, flags=['+verilator+rand+sampler+solver'])

# Each trial is one scope, of the assignment tried. Every k phase takes its first trial.
# The len phase is tried 32 times in the first call, and again in the call after 128 calls
# without trials
TRIAL = r'\(push 1\)\n *\(assert '
run('narrow_129', 129 + 32, flags=['+narrow=129'], regexp=TRIAL)
run('narrow_130', 130 + 32 * 2, flags=['+narrow=130'], regexp=TRIAL)

# The len phase that takes no trial, in every call, is solved in a scope of the kept base
run('narrow_129_scoped', 129, flags=['+narrow=129'], regexp=r'\(push 1\)\n *\(check-sat\)')

# 300 calls whose len trials all fit, one trial each for k and len, then 100 calls whose
# len trials almost never fit. Halving the counts every 256 trials makes only 20 of the
# latter pay 32 len trials; without it, all 100 would
run('decay', 300 * 2 + 100 + 20 * 32, flags=['+decay'], regexp=TRIAL)

# With the bound a range of len, every len trial is of the range: a trial for k and one for len
# in each call, and another of len for each that takes k's value, 1 in 10 to 16, about 10 in all,
# so at most 32 more (over 6 standard deviations); none of its phases is solved in a scope
run('ranged', (2 * 129, 2 * 129 + 32), flags=['+ranged=129'], regexp=TRIAL)
run('ranged_scoped', 0, flags=['+ranged=129'], regexp=r'\(push 1\)\n *\(check-sat\)')

# With ia equal to ib, both ranged, every ia trial is of both ranges, so fits: one per call
run('intersect', 50, flags=['+intersect=50'], regexp=r'\(push 1\)\n *\(assert \(= ia #b')

# With sa, of a class sharing an ordered base with another ordered class, equal to the ranged
# sb, every sa trial is of sb's values, so fits: one per call
run('sibling', 50, flags=['+sibling=50'], regexp=r'\(push 1\)\n *\(assert \(= sa #b')

# So with ea, ordered only in a randomize() with, equal to the ranged eb
run('inline', 50, flags=['+inline=50'], regexp=r'\(push 1\)\n *\(assert \(= ea #b')

# Each call of a new object pins fa in one trial, which always fits, and its other variables in
# trials fitting 15 in 16 times, with the variables and bits equalities hold at their values:
# 100 calls take 200 trials and about 7 more, so at most 32 more (over 9 standard deviations)
run('fixed', (2 * 100, 2 * 100 + 32), flags=['+fixed=100'], regexp=TRIAL)

# Each call of a new object pins a in one trial, which always fits, and x in trials fitting 11 in
# 12 times, with y following x and z following a: 100 calls take 200 trials and about 9 more, so
# at most 32 more (over 7 standard deviations)
run('derived', (2 * 100, 2 * 100 + 32), flags=['+derived=100'], regexp=TRIAL)

# A variable equal to an element it is solved before, and variables following others, take
# their values uniformly
run('spread', (0, 10**6), flags=['+spread=2048'], regexp=TRIAL)

# Each call of a new object of either order of a chain pins a in one trial and c0 in trials
# fitting 11 in 12 times, with the chain following c0: 2 x 50 calls take 200 trials and about 9
# more, so at most 32 more
run('chain', (2 * 100, 2 * 100 + 32), flags=['+chain=50'], regexp=TRIAL)

# Each call of a new object pins a in one trial, x in trials fitting 11 in 12 times with y
# following it, and w in trials fitting 31 in 32 times beside y's value: 100 calls take 300
# trials and about 12 more, so at most 40 more (over 7 standard deviations)
run('early', (3 * 100, 3 * 100 + 40), flags=['+early=100'], regexp=TRIAL)

# Each call of a new object of either order pins a in one trial and x in trials fitting 11 in
# 12 times, with the wider y following x: 2 x 50 calls take 200 trials and about 9 more, so at
# most 32 more (over 7 standard deviations)
run('wideeq', (2 * 100, 2 * 100 + 32), flags=['+wideeq=50'], regexp=TRIAL)

# Each call of a new object, held to a value of the calling object, pins fa in one trial and fb in
# trials fitting 15 in 16 times, with len at its value: 100 calls take 200 trials and about 7
# more, so at most 32 more (over 9 standard deviations)
run('caller', (2 * 100, 2 * 100 + 32), flags=['+caller=100'], regexp=TRIAL)

# A variable held whole in a phase before the phase of a variable reading it takes its value
# there; with its constraint turned off it is no longer held
test.execute(logfile=test.obj_dir + '/sim_heldearly.log', all_run_flags=['+heldearly=20'])

# A variable held whole is not pinned by a trial, as its constraint holds it in each: no trial of
# the 20 calls sends the 8192 bits of w
run('widehold', 0, flags=['+widehold=20'], regexp=r'\(assert \(= w #b')

# The classes with an order of their own or in a randomize() with, and those related to them,
# not StdOrders
test.file_grep(test.stats, r'Randomize, classes ordering variables\s+(\d+)', 23)

test.passes()
