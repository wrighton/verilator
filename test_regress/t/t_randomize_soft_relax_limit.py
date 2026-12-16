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
import shutil

import vltest_bootstrap

# Verilator's runtime policy and resource limits, through the tamper solver over z3
test.scenarios('vlt')
test.top_filename = "t/t_randomize_soft_relax_limit.v"

if not test.have_solver:
    test.skip("No constraint solver installed")
# The resource limit and the work the runtime sizes it from are z3's
if not shutil.which('z3'):
    test.skip("No z3 installed")

test.compile(verilator_flags2=['-CFLAGS -DVL_DEBUG'])

# The runs warned, once, that a solution is not spread: their hard constraints, or the soft kept
# of sim_budget, are slow under every limit, as the tamper solver makes them, the spreading's too
NOT_SPREAD = ('sim_directsolve.log', 'sim_twice_persist.log', 'sim_mergeholds.log',
              'sim_mergesolve.log', 'sim_mergesolve_persist.log', 'sim_pinned.log',
              'sim_pinned_bv.log', 'sim_budget.log')


def no_warning(path):
    """No warning, but for the runs of NOT_SPREAD, that a solution is not spread"""
    spread = 1 if os.path.basename(path) in NOT_SPREAD else 0
    test.file_grep_count(path, r'%Warning', spread)
    test.file_grep_count(path, r'Solver took too long spreading the solution', spread)


def same_as_golden(path, golden):
    """The log matches the golden but for the three warnings that a solution is not spread, of
    the classes whose hard constraints are slow under every limit, which the solver's sampling,
    spreading nothing, does not give"""
    test.file_grep_count(path, r'Solver took too long spreading the solution', 3)
    with open(path, encoding='utf-8') as fh:
        lines = [line for line in fh if 'Solver took too long spreading the solution' not in line]
    with open(path + '.unspread', 'w', encoding='utf-8') as fh:
        fh.writelines(lines)
    test.files_identical(path + '.unspread', golden, is_logfile=True)


def solver_checks(path):
    """Each check of a solver log: its limit, its reply, the assertions since a (reset), its
    scope depth, its command, and whether a scope was pushed since the (reset)"""
    limit = 0
    depth = 0
    pushed = False
    asserts = []
    checks = []
    with open(path, encoding='utf-8') as fh:
        lines = fh.read().split('\n')
    for i, line in enumerate(lines):
        m = re.match(r'  \(set-option :reproducible-resource-limit (\d+)\)$', line)
        if m:
            limit = int(m.group(1))
        elif line == '  (reset)':
            asserts = []
            depth = 0
            pushed = False
        elif line.startswith('  (push '):
            depth += int(line[8:-1])
            pushed = True
        elif line.startswith('  (pop '):
            depth -= int(line[7:-1])
        elif line.startswith('  (assert'):
            asserts.append(line)
        elif line.startswith('  (check-sat'):
            reply = lines[i + 1][2:] if i + 1 < len(lines) else ''
            checks.append((limit, reply, list(asserts), depth, line, pushed))
    return checks


def unlimited_at_level0(path, fallback=False):
    """After each limited check cut short or unsatisfied, the next plain check is limited, or
    else made with no scope pushed since a (reset); with fallback, one such is made"""
    checks = solver_checks(path)
    fell_back = False
    for i, check in enumerate(checks):
        if check[1] not in ('unknown', 'unsat') or not check[0]:
            continue
        after = next((c for c in checks[i + 1:] if c[4] == '  (check-sat)'), None)
        if after is None or after[0]:
            continue
        if after[5]:
            test.error(path + ": a check without a limit after a (push), after a limited check")
        fell_back = True
    if fallback and not fell_back:
        test.error(path + ": no check without a limit at level 0 after a limited check")


# The tamper solver answers unknown to a check under a resource limit that holds one of these,
# below the work given, of the softs above the solver's largest limit, then to every check until
# a (reset), as z3 may
slow = [
    '#x00005a5a@5000000000',  # Prio's mid soft
    '#x00000123',  # SlowHard's hard constraint
    'bvmul',  # Many's hard sum
    '(= #b1 (ite (__Vbool (__Vbv (bvule #x',  # Pick's dist picks
    '#x00005b5b@5000000000',  # Unsat's soft
    '(__Vbv (= __Vguard0 #b0))&(= a #x00001111)@5000000000',  # Guarded's soft a, guard holding
    '#x00007c7c',  # SoftOnly's soft
    '(or false',  # ManySoft's check dropping the softs left at once
    '#x00005c5c@5000000000',  # Cyc's soft
    '#x00005e5e@5000000000',  # CycR's soft
    '#x00004f4f@5000000000',  # SoftPick's soft
    '#x00001717@5000000000',  # HeldAA's soft of lowest priority
]
tamper = ('VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
          "TAMPER=slow_match TAMPER_WORK=100000000 TAMPER_MATCH='" + '|'.join(slow) + "'")
for flags, name, golden in (([], 'default', test.golden_filename),
                            (['+verilator+solver+soft+fail'], 'fail',
                             test.t_dir + '/' + test.name + '_strict.out')):
    test.execute(logfile=test.obj_dir + '/sim_' + name + '.log',
                 all_run_flags=flags,
                 run_env=tamper)
    same_as_golden(test.obj_dir + '/sim_' + name + '.log', golden)
    # With the solver sampling, which takes a random seed, the session built again after a
    # check cut short takes the seed it was built with
    solver_log = test.obj_dir + '/solver_sampled_' + name + '.log'
    test.execute(logfile=test.obj_dir + '/sim_sampled_' + name + '.log',
                 all_run_flags=flags +
                 ['+verilator+rand+sampler+solver', '+verilator+solver+file+' + solver_log],
                 expect_filename=golden,
                 run_env=tamper)
    test.file_grep(solver_log,
                   r'random-seed (\d+)\)\n(.*\n)*?  \(reset\)\n(.*\n)*?.*random-seed \1\)')
    # The same where the solver keeps the limit set when a scope is pushed for every check in
    # it, even once lifted, as z3 does, also over a persistent base
    for extra, tag in (([], ''), (['+verilator+solver+persist'], '_persist')):
        test.execute(logfile=test.obj_dir + '/sim_lift_' + name + tag + '.log',
                     all_run_flags=flags + extra,
                     run_env=tamper + ' TAMPER_LIFT=1')
        same_as_golden(test.obj_dir + '/sim_lift_' + name + tag + '.log', golden)

# Hard constraints slow by themselves, the soft fitting them, over nine calls. Each call checks a
# chunk of softs under the limit and the hard constraints alone, both cut short, then the hard
# constraints alone without a limit, whose work sizes the limit of the softs' checks
solver_log = test.obj_dir + '/solver_slowhard.log'
test.execute(logfile=test.obj_dir + '/sim_slowhard.log',
             all_run_flags=['+SLOWHARD=9', '+verilator+solver+file+' + solver_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_MATCH='#x00000123' TAMPER_WORK=100000000")
# The chunk of the soft is cut short in each call, then decided under the limit sized from the
# work
test.file_grep_count(
    solver_log, r'^  \(assert \(= #b1 \(__Vbv \(= c #x00004444\)\)\)\)\n'
    r'  \(check-sat\)\n< unknown$', 9)

# Hard constraints slow by themselves, and dists on the elements of a sum, drawn first after the
# relaxation: their check, with assumptions, is made in the relaxation's session, the soft kept
# asserted in a scope, under the limit sized from the hard constraints' work, which takes it;
# the spreading after, under its own limit, is cut short, the solution found stands, warned of
solver_log = test.obj_dir + '/solver_slowfree.log'
test.execute(logfile=test.obj_dir + '/sim_slowfree.log',
             all_run_flags=['+SLOWFREE', '+verilator+solver+file+' + solver_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_MATCH='#x00000246' TAMPER_WORK=100000000")
test.file_grep_count(test.obj_dir + '/sim_slowfree.log', r'%Warning', 1)
test.file_grep(test.obj_dir + '/sim_slowfree.log', r'Solver took too long spreading the solution')
test.file_grep(
    solver_log, r'  \(push 1\)\n  \(assert \(= #b1 \(__Vbv \(= c #x00004545\)\)\)\)\n'
    r'  \(set-option :reproducible-resource-limit [1-9]\d{8,}\)\n'
    r'((?!  \(check)[^\n]*\n)*?  \(assert __Vpre0\)\n  \(check-sat\)\n< sat$')

# MergePins, the check of the sum drawn first cut short too (the fourth limited check): the
# sum asserted at level 0 of the session built again, checked without a limit, is kept
pin_cut_log = test.obj_dir + '/solver_mergepins_cut.log'
test.execute(logfile=test.obj_dir + '/sim_mergepins_cut.log',
             all_run_flags=['+MERGEPINS', '+verilator+solver+file+' + pin_cut_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=cut_at TAMPER_CUTS=1,2,4')
test.file_grep(
    pin_cut_log, r'  \(assert __Vpre0\)\n  \(check-sat\)\n< unknown\n'
    r'((?!  \(check)[^\n]*\n)*?  \(reset\)\n((?!  \(push|  \(check)[^\n]*\n)*?'
    r'  \(assert __Vpre0\)\n  \(check-sat\)\n< sat$')

# A uniqueness constraint alone is a hard constraint: the soft is checked under the limit, and,
# slow, is undecided
test.execute(logfile=test.obj_dir + '/sim_uniquesoft.log',
             all_run_flags=['+UNIQUESOFT'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_MATCH='#x7171'")
test.file_grep(test.obj_dir + '/sim_uniquesoft.log', r'took too long deciding this soft')

# The same in phases: the phase's check after the relaxation, which found the hard constraints
# slow and dropped the soft, is made first in a scope under a limit, then at level 0
phased_drop_log = test.obj_dir + '/solver_phaseddrop.log'
test.execute(logfile=test.obj_dir + '/sim_phaseddrop.log',
             all_run_flags=['+PHASEDDROP', '+verilator+solver+file+' + phased_drop_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_MATCH='#x00000e0e' TAMPER_WORK=100000000")
no_warning(test.obj_dir + '/sim_phaseddrop.log')
unlimited_at_level0(phased_drop_log)

# A soft that conflicts with the hard constraints, in phases, over a persistent base: the
# phase's check after the soft is dropped is limited, in a scope; cut short (the tamper solver
# cuts the 2nd limited check), it is made again without a limit with no scope pushed since a
# (reset)
for flags, name, env in (([], 'phaseunsat', 'VERILATOR_SOLVER="z3 --in"'),
                         ([], 'phaseunsat_cut', 'TAMPER=cut_at TAMPER_CUTS=2'),
                         (['+verilator+solver+persist'], 'phaseunsat_persist',
                          'VERILATOR_SOLVER="z3 --in"'), (['+verilator+solver+persist'
                                                           ], 'phaseunsat_persist_cut',
                                                          'TAMPER=cut_at TAMPER_CUTS=2')):
    unsat_log = test.obj_dir + '/solver_' + name + '.log'
    if env.startswith('TAMPER'):
        env = 'VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' + env
    test.execute(logfile=test.obj_dir + '/sim_' + name + '.log',
                 all_run_flags=['+PHASEUNSAT', '+verilator+solver+file+' + unsat_log] + flags,
                 run_env=env)
    no_warning(test.obj_dir + '/sim_' + name + '.log')
    unlimited_at_level0(unsat_log, fallback=name.endswith('_cut'))

# With the solver's sampling, the hard constraints slow (the first two limited checks cut short),
# a sum drawn first and members in no constraint: the check of the sum cut short (the third),
# the members are still tied to random values, at level 0 of the session built again; or the
# check tying them cut short (the fourth), the sum accepted is kept in the session built again
# (the ties conflicting with the members' constraint, in the session built again after that
# too); with a looser constraint, the ties hold in the first session built again
for flag, cuts in (('FREEPINS', '1,2,3'), ('FREEPINS', '1,2,4'), ('FIRSTREBUILD', '1,2,4')):
    test.execute(logfile=test.obj_dir + '/sim_' + flag.lower() + '_' + cuts.replace(',', '_') +
                 '.log',
                 all_run_flags=['+' + flag, '+verilator+rand+sampler+solver'],
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 'TAMPER=cut_at TAMPER_CUTS=' + cuts)

# MergePins with the hard constraints slow under every limit (default sampler and the
# solver's): the check of the sum drawn first, under the limit sized from their work, else at
# level 0 without one, keeps the weighted sum
for flags in ([], ['+verilator+rand+sampler+solver']):
    test.execute(logfile=test.obj_dir + '/sim_mergepins_slow' + str(len(flags)) + '.log',
                 all_run_flags=['+MERGEPINS'] + flags,
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 "TAMPER=slow_match TAMPER_MATCH='#x00000e0e' TAMPER_WORK=100000000")

# MergePins and MergeOwn together, with the solver's sampling, the first two limited checks cut
# short: each check after the hard constraints' check alone, without a limit, is limited, or made
# with no scope pushed since a (reset)
pins_own_log = test.obj_dir + '/solver_pinsown.log'
test.execute(logfile=test.obj_dir + '/sim_pinsown.log',
             all_run_flags=[
                 '+PINSOWN', '+verilator+rand+sampler+solver',
                 '+verilator+solver+file+' + pins_own_log
             ],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=cut_at TAMPER_CUTS=1,2')
checks = solver_checks(pins_own_log)
cal = next(i for i, c in enumerate(checks) if i and c[0] == 0 and c[1] == 'sat')
for c in checks[cal + 1:]:
    if not c[0] and c[5]:
        test.error("A check without a limit after a (push), after the hard constraints' check")

# KeptHolds with x forced too: the soft on x, cut short alone, holds in the model of the hard
# constraints' check alone, so is kept with no check of it: 8 checks in all
forced_log = test.obj_dir + '/solver_keptforced.log'
test.execute(logfile=test.obj_dir + '/sim_keptforced.log',
             all_run_flags=['+KEPTFORCED', '+verilator+solver+file+' + forced_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=cut_at TAMPER_CUTS=1,4,5')
test.file_grep_count(forced_log, r'^  \(check-sat', 8)

# MergeSolve with an array, whose values the model of the check of the hard constraints alone
# holds, read for the solution, with no check after it but the soft's, the spreading after cut
# short; and with every member's rand_mode off, the check of the values, with no spreading
for flag in ('MERGEARR', 'MERGENONE'):
    name = flag.lower()
    merge_log = test.obj_dir + '/solver_' + name + '.log'
    test.execute(logfile=test.obj_dir + '/sim_' + name + '.log',
                 all_run_flags=['+' + flag, '+verilator+solver+file+' + merge_log],
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 "TAMPER=slow_match TAMPER_MATCH='#x00000e0e' TAMPER_WORK=100000000")
    spread = 1 if flag == 'MERGEARR' else 0
    test.file_grep_count(test.obj_dir + '/sim_' + name + '.log', r'%Warning', spread)
    test.file_grep_count(test.obj_dir + '/sim_' + name + '.log',
                         r'Solver took too long spreading the solution', spread)
    if flag == 'MERGEARR':
        checks = solver_checks(merge_log)[1:]
        unlimited = [i for i, c in enumerate(checks) if c[0] == 0]
        after = 0
        for c in checks[unlimited[0] + 1:]:
            if c[4] != '  (check-sat)':
                break
            after += 1
        if len(unlimited) != 1 or after != 1:
            test.error("The array's values are not read from the model held")

# With the solver's sampling, the first chunk and the hard constraints cut short (the first two
# limited checks), so the hard constraints checked alone without a limit, whose model the solve
# would reuse with no soft kept but for a sum drawn first or members in no constraint, tied to
# random values, which are of the checks after; the members also with the hard constraints slow,
# the check tying them cut short, then tied at level 0 of the session built again
for flags, name, env in ((['+MERGEPINS'], 'mergepins', 'TAMPER=cut_at TAMPER_CUTS=1,2'),
                         (['+MERGEOWN'], 'mergeown', 'TAMPER=cut_at TAMPER_CUTS=1,2'),
                         (['+MERGEOWN'], 'mergeown_slow',
                          "TAMPER=slow_match TAMPER_MATCH='#x00000e0e' TAMPER_WORK=100000000")):
    test.execute(logfile=test.obj_dir + '/sim_' + name + '.log',
                 all_run_flags=flags + ['+verilator+rand+sampler+solver'],
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' + env)

# Sizes the tamper solver answers over the array limit, solved again for them, the hard
# constraints slow (the first two limited checks cut short): measured once in the call, not again
# by the solve of the sizes, whose first size check (the ninth limited check) is cut short, and
# the sizes chosen again without a limit in the session built again, as a model over the limit
# shows no size fails to fit it
size_log = test.obj_dir + '/solver_sizecut.log'
test.execute(logfile=test.obj_dir + '/sim_sizecut.log',
             all_run_flags=[
                 '+SIZECUT', '+verilator+rand+array+max+9', '+verilator+solver+file+' + size_log
             ],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=cut_at TAMPER_CUTS=1,2,9 " +
             "TAMPER_SIZES_OVER='__Vx_size|__Vy_size=#x00000400'")
no_warning(test.obj_dir + '/sim_sizecut.log')
test.file_grep_count(size_log, r'^  \(get-info :all-statistics\)$', 2)
test.file_grep(
    size_log, r'  \(check-sat-assuming \(__Vsz0\)\)\n< unknown\n'
    r'((?!  \(check)[^\n]*\n)*?  \(reset\)\n((?!  \(check)[^\n]*\n)*?'
    r'  \(check-sat-assuming \(__Vsz0\)\)\n< sat$')
# The same with a later check cut short (the fourteenth), after the size checks: no check
# follows in the session cut short
test.execute(logfile=test.obj_dir + '/sim_sizecut_late.log',
             all_run_flags=['+SIZECUT', '+verilator+rand+array+max+9'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=cut_at TAMPER_CUTS=1,2,14 " +
             "TAMPER_SIZES_OVER='__Vx_size|__Vy_size=#x00000400'")
no_warning(test.obj_dir + '/sim_sizecut_late.log')

# The hard constraints slow (the tamper solver cuts the first two limited checks), the soft
# holding in the model of their check alone: a sum drawn first,
# or members tied to random values, are not of that model, but of the checks after, whose values
# the call returns
pin_log = test.obj_dir + '/solver_pinheld.log'
test.execute(logfile=test.obj_dir + '/sim_pinheld.log',
             all_run_flags=['+PINHELD', '+verilator+solver+file+' + pin_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=cut_at TAMPER_CUTS=1,2')
# The check of the sum drawn first, asserted, satisfied, is the solve's: no check of the same
# assertions follows it
test.file_grep_count(pin_log, r'^  \(assert __Vpre0\)\n  \(check-sat\)\n< sat$', 1)
test.file_grep_not(
    pin_log, r'  \(assert __Vpre0\)\n  \(check-sat\)\n< sat\n'
    r'((?!  \(check|  \(assert|  \(reset)[^\n]*\n)*'
    r'  \(check-sat(-assuming \( *(__Vpre0)?\))?\)\n')
with open(pin_log, encoding='utf-8') as fh:
    pinned = re.findall(r'\(= d__Vs0000000\d \(_ bv(\d+) 4\)\)',
                        re.search(r'\(assert \(=> __Vpre0 [^\n]*', fh.read()).group(0))
with open(test.obj_dir + '/sim_pinheld.log', encoding='utf-8') as fh:
    got = re.search(r'D=([\d ]+)', fh.read()).group(1).split()
if got != pinned:
    test.error("The sum drawn first is not the solution's: %s, drawn %s" % (got, pinned))
free_log = test.obj_dir + '/solver_freeheld.log'
test.execute(logfile=test.obj_dir + '/sim_freeheld.log',
             all_run_flags=['+FREEHELD', '+verilator+solver+file+' + free_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=cut_at TAMPER_CUTS=1,2')
with open(free_log, encoding='utf-8') as fh:
    tied = {
        int(m.group(1), 16): int(m.group(2), 2)
        for m in re.finditer(r'\(assert \(= __Va\d+ \(= f__Vs0000000(\d) #b([01]+)\)\)\)',
                             fh.read())
    }
with open(test.obj_dir + '/sim_freeheld.log', encoding='utf-8') as fh:
    m = re.search(r'F1=(\d+) F2=(\d+)', fh.read())
if [int(m.group(1)), int(m.group(2))] != [tied.get(1), tied.get(2)]:
    test.error("The members in no constraint are not tied to their random values")

# Three phases, the soft dropped: the later phases, which keep none, check as without a
# relaxation, with no check in a scope under a limit first
phase3_log = test.obj_dir + '/solver_phase3.log'
test.execute(logfile=test.obj_dir + '/sim_phase3.log',
             all_run_flags=['+PHASE3', '+verilator+solver+file+' + phase3_log],
             run_env='VERILATOR_SOLVER="z3 --in"')
with open(phase3_log, encoding='utf-8') as fh:
    later = fh.read().split('  (reset)\n', 2)[-1]
if re.search(r'  \(set-option :reproducible-resource-limit [1-9]\d*\)\n  \(check-sat\)\n', later):
    test.error("A later phase keeping no soft makes a check under a limit first")

# KeptCal, with the soft kept holding in the model of the check of the hard constraints alone:
# the chunk of both cut short (the first limited check), the soft on y kept, then the soft on x
# alone (the fourth) and the hard constraints with the soft kept (the fifth): that model shows
# the soft kept fits, with no check of it with them; the next check is of the soft cut short
# alone
holds_log = test.obj_dir + '/solver_keptholds.log'
test.execute(logfile=test.obj_dir + '/sim_keptholds.log',
             all_run_flags=['+KEPTHOLDS', '+verilator+solver+file+' + holds_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=cut_at TAMPER_CUTS=1,4,5')
no_warning(test.obj_dir + '/sim_keptholds.log')
checks = solver_checks(holds_log)
cal = max(i for i, c in enumerate(checks)
          if i and c[0] == 0 and c[1] == 'sat' and c[4] == '  (check-sat)')
if not any('(= x #x1111)' in a for a in checks[cal + 1][2]):
    test.error("The soft kept is checked again with the hard constraints after their check alone")

# Hard constraints slow by themselves, a soft kept and one dropped: the solve's check after the
# relaxation is made at level 0 without a limit at once, not first in a scope under one, as the
# hard constraints were found slow in the call
direct_log = test.obj_dir + '/solver_directsolve.log'
test.execute(logfile=test.obj_dir + '/sim_directsolve.log',
             all_run_flags=['+DIRECTSOLVE', '+verilator+solver+file+' + direct_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_MATCH='#x00000e0e' TAMPER_WORK=100000000")
no_warning(test.obj_dir + '/sim_directsolve.log')
checks = solver_checks(direct_log)
last_unsat = max(i for i, c in enumerate(checks) if c[1] == 'unsat' and c[0])
solve = next(c for c in checks[last_unsat + 1:] if c[4] == '  (check-sat)')
if solve[0] or solve[5] or solve[1] != 'sat':
    test.error("The solve's check after the relaxation is not made at level 0 without a limit")

# Two softs, each cut short alone, as is the first chunk and the check of the hard constraints
# (the tamper solver cuts the limited checks 1, 2, 3 and 5): the hard constraints, found slow,
# are checked alone and measured once; each soft is then checked alone, and kept
twice_log = test.obj_dir + '/solver_twice.log'
test.execute(logfile=test.obj_dir + '/sim_twice.log',
             all_run_flags=['+TWICE', '+verilator+solver+file+' + twice_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=cut_at TAMPER_CUTS=1,2,3,5')
no_warning(test.obj_dir + '/sim_twice.log')
test.file_grep_count(twice_log, r'^  \(get-info :all-statistics\)$', 2)
# Also with the hard constraints slow, over a persistent base: the softs are checked, and kept,
# in scopes over the session the check of the hard constraints alone was made at level 0 of
test.execute(logfile=test.obj_dir + '/sim_twice_persist.log',
             all_run_flags=['+TWICE', '+verilator+solver+persist'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_MATCH='#x00000123' TAMPER_WORK=100000000")
no_warning(test.obj_dir + '/sim_twice_persist.log')

# Hard constraints slow by themselves, and a soft that holds in the model of their check alone
# without a limit, kept: that model is still the solution, so each call makes one check without
# a limit
holds_log = test.obj_dir + '/solver_mergeholds.log'
test.execute(logfile=test.obj_dir + '/sim_mergeholds.log',
             all_run_flags=['+MERGEHOLDS', '+verilator+solver+file+' + holds_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_MATCH='#x00000e0e' TAMPER_WORK=100000000")
no_warning(test.obj_dir + '/sim_mergeholds.log')
unlimited = [c for c in solver_checks(holds_log)[1:] if c[0] == 0 and c[4] == '  (check-sat)']
if len(unlimited) != 2:
    test.error("Checks without a limit over two calls: %d, not 2" % len(unlimited))

# A chunk of 130 softs takes twice the limit of a few: one slow under the usual limit alone but
# not under twice it is decided by the first check of the chunk
chunk_log = test.obj_dir + '/solver_manychunk.log'
test.execute(logfile=test.obj_dir + '/sim_manychunk.log',
             all_run_flags=['+MANYCHUNK', '+verilator+solver+file+' + chunk_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_MATCH='d__Vs00000081' TAMPER_WORK=30000000")
test.file_grep(
    chunk_log, r'  \(assert \(= #b1 __Vsoft0_0\)\)\n((?!  \(check)[^\n]*\n)*?'
    r'  \(check-sat\)\n< sat$')

# A soft the hard constraints force, kept, and another, slow to decide: the soft kept is checked
# again with the hard constraints, slow, under the raised limit, cut short too, and kept all
# the same; the other is undecided: dropped, or with the fail option the call returns 0. The
# tamper solver answers a value asked after a check cut short, of no model, with the soft held
for flags, name in (([], 'fits'), (['+verilator+solver+soft+fail'], 'fits_fail')):
    test.execute(logfile=test.obj_dir + '/sim_' + name + '.log',
                 all_run_flags=['+FITS'] + flags,
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 "TAMPER=slow_match TAMPER_MATCH='#x00000064&(= ff #b1)' " +
                 'TAMPER_GET_AFTER_UNKNOWN=1')
    test.file_grep(test.obj_dir + '/sim_' + name + '.log', r'took too long deciding this soft')

# A soft kept, then the next cut short alone and the hard constraints with the soft kept too:
# the hard constraints are checked alone without a limit, the soft kept not among them, and the
# soft kept is checked with them again only under a limit, for the model the next soft is
# evaluated in. The tamper solver cuts the 1st, 4th and 5th limited checks short.
kept_log = test.obj_dir + '/solver_keptcal.log'
test.execute(logfile=test.obj_dir + '/sim_keptcal.log',
             all_run_flags=['+KEPTCAL', '+verilator+solver+file+' + kept_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=cut_at TAMPER_CUTS=1,4,5')
no_warning(test.obj_dir + '/sim_keptcal.log')
# The model of the last check of a relaxation is reused by z3 only: with another, the solve's
# check is made
named_log = test.obj_dir + '/solver_keptcal_named.log'
test.execute(logfile=test.obj_dir + '/sim_keptcal_named.log',
             all_run_flags=['+KEPTCAL', '+verilator+solver+file+' + named_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=cut_at TAMPER_CUTS=1,4,5 TAMPER_NAME=tamper')
plain = [
    len([c for c in solver_checks(log) if c[4] == '  (check-sat)'])
    for log in (kept_log, named_log)
]
if plain[1] != plain[0] + 1:
    test.error("Checks with a solver other than z3: %d against %d" % (plain[1], plain[0]))

kept_soft = '(assert (= #b1 (__Vbv (= y #x2222))))'
checks = solver_checks(kept_log)
first_cut = next(i for i, c in enumerate(checks) if c[1] == 'unknown')
calibrations = [i for i, c in enumerate(checks) if i > first_cut and c[0] == 0 and c[1] == 'sat']
if not calibrations:
    test.error("No check of the hard constraints without a limit")
cal = calibrations[0]
if any(kept_soft in a for a in checks[cal][2]):
    test.error("The soft kept is in the check of the hard constraints without a limit")
witness = checks[cal + 1]
if not witness[0] or not any(kept_soft in a for a in witness[2]) or witness[1] != 'sat':
    test.error("The soft kept is not checked again under a limit after the hard constraints")

# Hard constraints slow by themselves, and a soft that conflicts with them, dropped: the
# check of the hard constraints alone, without a limit, is the solve's, whose model is the
# solution, so each call makes one check without a limit
for flags, name in (([], 'mergesolve'), (['+verilator+solver+persist'], 'mergesolve_persist')):
    merge_log = test.obj_dir + '/solver_' + name + '.log'
    test.execute(logfile=test.obj_dir + '/sim_' + name + '.log',
                 all_run_flags=['+MERGESOLVE', '+verilator+solver+file+' + merge_log] + flags,
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 "TAMPER=slow_match TAMPER_MATCH='#x00000e0e' TAMPER_WORK=100000000")
    no_warning(test.obj_dir + '/sim_' + name + '.log')
    checks = solver_checks(merge_log)[1:]
    unlimited = [i for i, c in enumerate(checks) if c[0] == 0]
    if len(unlimited) != 2:
        test.error("Checks without a limit over two calls: %d, not 2" % len(unlimited))
    # After it, the check of the soft alone, and none of the solve before the spreading's
    for i in unlimited:
        after = 0
        for c in checks[i + 1:]:
            if c[4] != '  (check-sat)':
                break
            after += 1
        if after != 1:
            test.error("Checks after the hard constraints' check without a limit: %d" % after)

# Hard constraints slow by themselves under many softs: the first chunk cut short, the hard
# constraints are checked next, not after halving the chunk down to one soft, so two checks
# are cut short before the work of the hard constraints alone is measured
many_log = test.obj_dir + '/solver_many.log'
test.execute(logfile=test.obj_dir + '/sim_many.log',
             all_run_flags=['+MANY', '+verilator+solver+file+' + many_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_MATCH='bvmul' TAMPER_WORK=100000000")
with open(many_log, encoding='utf-8') as fh:
    before = fh.read().split(':rlimit-count', 1)[0]
cut = len(re.findall(r'^  \(check-sat\)\n< unknown$', before, re.M))
if cut != 2:
    test.error("Checks cut short before the hard constraints were measured: %d, not 2" % cut)

# The limit sized from the work of hard constraints slow by themselves over many elements is at
# most the solver's largest
solver_log = test.obj_dir + '/solver_hintcap.log'
test.execute(logfile=test.obj_dir + '/sim_hintcap.log',
             all_run_flags=['+HINTCAP', '+verilator+solver+file+' + solver_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_MATCH='#x1357' TAMPER_WORK=4000000000")
test.file_grep(solver_log, r'resource-limit 4294967295\)')
with open(solver_log, encoding='utf-8') as fh:
    if max(int(n) for n in re.findall(r'resource-limit (\d+)\)', fh.read())) > 0xffffffff:
        test.error("A resource limit above the solver's largest")

# A soft alone cut short that holds in the model of the hard constraints and the softs kept is
# kept, with no further check: it fits them. Also with the model's values written as indexed
# literals, as SMT-LIB 2.6 allows
for bv in ('', 'TAMPER_BV=1 '):
    logfile = test.obj_dir + '/sim_pinned' + ('_bv' if bv else '') + '.log'
    test.execute(logfile=logfile,
                 all_run_flags=['+PINNED'],
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' + bv +
                 "TAMPER=slow_match TAMPER_WORK=100000000 TAMPER_MATCH='(= ff #b1)'")
    no_warning(logfile)

# A relaxation that found the hard constraints slow: the later phases of the call, whose
# solution starts from its, keep the soft it kept
# no check without a limit after a check cut short is made in a scope
phased_log = test.obj_dir + '/solver_phased.log'
test.execute(
    logfile=test.obj_dir + '/sim_phased.log',
    all_run_flags=['+PHASED', '+verilator+solver+file+' + phased_log],
    run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
    "TAMPER=slow_match TAMPER_WORK=100000000 TAMPER_MATCH='#x00000d0d&~(= a #|#x00002c2c'")
no_warning(test.obj_dir + '/sim_phased.log')
unlimited_at_level0(phased_log)
# The same with the solver's sampling, whose phases are built with a solver seed: the session
# built again at level 0 after the relaxation, for the phase's check of its free elements,
# replays the seed of the phase in progress
test.execute(
    logfile=test.obj_dir + '/sim_phased_sampled.log',
    all_run_flags=['+PHASED', '+verilator+rand+sampler+solver'],
    run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
    "TAMPER=slow_match TAMPER_WORK=100000000 TAMPER_MATCH='#x00000d0d&~(= a #|#x00002c2c'")
no_warning(test.obj_dir + '/sim_phased_sampled.log')
# Also with the soft slow only once a is pinned, in the later phase alone
test.execute(logfile=test.obj_dir + '/sim_phased_pinned.log',
             all_run_flags=['+PHASED'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_WORK=100000000 TAMPER_MATCH='#x00002c2c&(= a #'")
no_warning(test.obj_dir + '/sim_phased_pinned.log')

# Else it is checked alone as the first check of a session built again, which decides it here
test.execute(logfile=test.obj_dir + '/sim_fresh.log',
             all_run_flags=['+FRESH'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_WORK=100000000 TAMPER_FRESH=2 TAMPER_MATCH='#x00003a3a'")
no_warning(test.obj_dir + '/sim_fresh.log')
# Also if the model's value of the soft is not given, which is then no witness
for flags, name in (([], 'fresh_unsupported'), (['+verilator+solver+soft+fail'],
                                                'fresh_unsupported_fail')):
    test.execute(logfile=test.obj_dir + '/sim_' + name + '.log',
                 all_run_flags=['+FRESH'] + flags,
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 "TAMPER=slow_match TAMPER_WORK=100000000 TAMPER_FRESH=2 " +
                 "TAMPER_GET_UNSUPPORTED='#x00003a3a' TAMPER_MATCH='#x00003a3a'")
    no_warning(test.obj_dir + '/sim_' + name + '.log')

# A soft that takes more work than the usual limit allows, decided alone in a session built again
# under the larger limit of a soft checked alone, is kept
test.execute(logfile=test.obj_dir + '/sim_budget.log',
             all_run_flags=['+BUDGET'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_WORK=100000000 TAMPER_MATCH='#x00002b2b'")
no_warning(test.obj_dir + '/sim_budget.log')

# A soft that conflicts with the hard constraints, cut short in a chunk of it alone, then found
# conflicting alone in a session built again: the soft of lower priority, in the chunk found
# conflicting with it, is checked again, and kept
test.execute(logfile=test.obj_dir + '/sim_staleend.log',
             all_run_flags=['+STALEEND'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_FRESH=2 TAMPER_MATCH='#x00000014&~#x00003c3c'")
# The same with the soft undecided alone in the session built again too: dropped, and the soft of
# lower priority checked again, and kept
test.execute(logfile=test.obj_dir + '/sim_staleend_undecided.log',
             all_run_flags=['+STALEEND'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_MATCH='#x00000014&~#x00003c3c'")
test.file_grep_count(test.obj_dir + '/sim_staleend_undecided.log',
                     r'took too long deciding this soft', 1)

# Two softs that take more work than the usual limit: the first, undecided under the larger
# limit too, is dropped alone, and the second is checked alone under the usual limit, so a call
# spends the larger limit without a decision once; it is undecided and dropped too, and the soft
# after them kept
test.execute(logfile=test.obj_dir + '/sim_twoslow.log',
             all_run_flags=['+TWOSLOW'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_WORK=100000000 " +
             "TAMPER_MATCH='#x00000a0a@5000000000|#x00000b0b'")
test.file_grep_count(test.obj_dir + '/sim_twoslow.log', r'took too long deciding this soft', 2)
# The same with the first decided under the larger limit: the second, and the soft after them,
# whose checks hold the first kept, are checked alone under the larger limit too, and all kept
test.execute(logfile=test.obj_dir + '/sim_twoslow_kept.log',
             all_run_flags=['+TWOSLOW', '+BOTHKEPT'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             "TAMPER=slow_match TAMPER_WORK=100000000 TAMPER_MATCH='#x00000a0a|#x00000b0b'")
test.file_grep_count(test.obj_dir + '/sim_twoslow_kept.log', r'took too long deciding this soft',
                     0)

# A later phase restarting the exhausted randc cycle relaxes the softs again, which fit
test.execute(logfile=test.obj_dir + '/sim_cyclesoft.log',
             all_run_flags=['+CYCLESOFT'],
             run_env='VERILATOR_SOLVER="z3 --in"')

test.passes()
