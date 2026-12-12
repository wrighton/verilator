#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import re
import shutil

import vltest_bootstrap

test.scenarios('vlt')

if not test.have_solver:
    test.skip("No constraint solver installed")

# Arrays stay SMT arrays, so the replies have select terms to mangle
test.compile(
    verilator_flags2=['-fno-constraint-fast', '-fno-constraint-scalar', '-CFLAGS -DVL_DEBUG'])

# 16 randomize calls; each entry names the reply the solver mangles
runs = [
    ('bad_base', 1, 15),  # a base character that is not b, o, x or h
    ('bad_digits', 1, 15),  # digits outside the stated base are not a number
    ('bad_index', 1, 15),  # a malformed array select index
    ('bad_value', 1, 15),  # a value with no base must not commit the earlier one
    ('bad_value', 4, 16),  # an unusable value in the reply to a spreading query
    ('bare_hash', 1, 15),  # a value that is only "#"
    ('bin_literals', 1, 16),  # every literal, select indices too, in binary
    ('binary', 1, 16),  # binary values
    ('bv_digits', 1, 15),  # an indexed literal of non-decimal digits
    ('bv_long', 1, 15),  # an indexed literal of more digits than its width allows
    ('bv_overflow', 1, 15),  # an indexed literal whose value does not fit its width
    ('bv_sort', 1, 15),  # an indexed literal of another width than the variable
    ('bv_spaced', 1, 16),  # indexed literals split by tabs and newlines
    ('core_junk', 1, 16),  # garbage opens the core reply, then the pipe closes
    ('crlf', 1, 16),  # CRLF line endings
    ('diversity_model', 2, 16),  # a diversity round answers with an unusable value
    ('dup_model', 1, 15),  # the same variable answered twice
    ('err_assume', 1, 16),  # error in place of the unsat assumptions
    ('err_core', 1, 16),  # error in place of the unsat core
    ('err_extra', 4, 15),  # error replying to a soft constraint, ahead of the relaxation status
    # A later error whose text holds a marker-like line. The runtime sends nothing after the
    # rejected status, so the later error answers the next call, which fails too
    ('err_marker', 4, 14),
    ('err_multiline', 2, 15),  # solver rejects a command with an error spanning two lines
    ('err_once', 2, 15),  # solver rejects a command instead of answering
    ('err_once', 9, 16),  # a rejected phase diversity round still lets the call pass
    ('err_phase', 1, 15),  # error in place of an intermediate phase value reply
    ('err_reply', 1, 15),  # error in place of an S-expression reply
    ('err_reply', 5, 16),  # error in place of the reply to a spreading query
    ('err_trunc', 2, 0),  # unterminated error, then the pipe closes
    ('err_unbal', 2, 15),  # a rejection error closing more parens than it opens
    ('err_unbal_cont', 2, 15),  # a rejection error with the extra paren on a continuation line
    # A bare word in place of the unsat assumptions, of each solver started: each call keeps
    # the solution found before spreading, so the solver is restarted but never given up
    ('garbage_assume', 1, 16),
    ('garbage_model', 1, 15),  # half-valid model must not reach the variables
    ('garbage_status', 2, 15),  # a word that is not a status
    ('garbage_status', 15, 15),  # a phased check-sat that does not answer with a status
    ('high_digit', 1, 15),  # a digit legal for some base but not the stated one
    ('indent', 1, 16),  # leading whitespace before every reply
    ('low_digit', 1, 15),  # a character below any digit or letter
    ('model_trunc', 1, 0),  # unterminated model, then the pipe closes
    # Unterminated reply to a spreading query, then the pipe closes, in each solver started: a
    # flat call keeps the solution found before spreading, and a phased call, which spreads
    # each layer, fails, but the solver is restarted and never given up. A call pausing
    # spreading after a break keeps its solver, which then cuts a solve short.
    ('model_trunc', 4, 11),
    ('multiline', 1, 16),  # S-expression split one token per line
    ('no_digits', 1, 15),  # a base marker with no digits after it
    ('octal', 1, 16),  # octal values
    ('oor_assume', 1, 16),  # unsat assumptions naming only an out-of-range literal
    ('phase_model', 1, 15),  # error in place of the final phased model
    ('phase_trunc', 1, 12),  # unterminated phase value reply, then the pipe closes
    ('phase_trunc', 2, 12),  # the same in a phase diversity round, after which the call fails
    ('select_arity', 1, 15),  # an element of a one-dimensional array with two indices
    ('select_carry', 1, 15),  # an indexed index of 2^32, whose low bits name q[0]
    ('select_digit', 1, 15),  # a select with a bare digit after its index
    ('select_dup', 1, 15),  # one element answered twice, in two notations
    ('select_empty', 1, 15),  # a select of an array with no element
    ('select_extra', 1, 15),  # a select with a term after its index
    ('select_lead', 1, 15),  # a select with a bare digit before its index
    ('select_narrow', 1, 15),  # an index narrower than its sort
    ('select_octal', 1, 15),  # a select with an octal index of another width
    ('select_prefix', 1, 15),  # a misspelled select operator
    ('select_scalar', 1, 15),  # a select of a variable that is not an array
    ('select_unknown', 1, 15),  # an index within its sort naming no element
    ('select_whole', 1, 15),  # a whole array answered as one value
    ('select_wide', 1, 15),  # an index wider than its sort, which must not alias q[0]
    ('short_model', 1, 15),  # a model missing a requested variable is not a model
    ('success', 1, 16),  # print-success echo ahead of every reply
    ('unknown_once', 2, 15),  # unknown answers one check-sat
    ('unknown_once', 9, 16),  # unknown answers a spreading check
    ('unknown_reason_once', 2, 15),  # the same with its reason, as cvc5 gives under a limit
    ('unknown_reason_once', 9, 16),
    # The Packet hard check fails; Softy's soft check, limited, is cut short alone, then
    # decided alone as the first check of a session built again
    ('unknown_twice', 2, 15),
    ('unknown_var', 1, 15),  # a variable that was never requested
    ('unknown_var', 4, 16),  # a spreading query answered with too many values
    ('unsupported_once', 2, 15),  # command not supported, so no status ever comes
    ('upper_hex', 1, 16),  # uppercase hex digits
    ('value_digit', 1, 15),  # a value with a bare digit after it
    ('value_lead', 1, 15),  # a value with a bare digit before it
    ('value_narrow', 1, 15),  # a binary value narrower than its variable
    ('value_wide', 1, 15),  # a hex value wider than its variable
]

for mode, at, npass in runs:
    logfile = test.obj_dir + '/sim_' + mode + '_' + str(at) + '.log'
    test.execute(logfile=logfile,
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 'TAMPER=' + mode + ' TAMPER_AT=' + str(at))
    test.file_grep(logfile, r'NPASS=(\d+)', npass)

# The reason given with unknown is read as unknown: a check-sat out of time, not a reply
# that is no status
for at in (2, 9):
    test.file_grep_not(test.obj_dir + '/sim_unknown_reason_once_' + str(at) + '.log',
                       r'did not answer with a status')
test.file_grep(test.obj_dir + '/sim_unknown_reason_once_2.log', r'Solver returned unknown')

# An array with no element has no element a select can name
test.file_grep(test.obj_dir + '/sim_select_empty_1.log',
               r"Unable to parse solver's response: invalid array index")

# Every literal, select indices too, as an indexed (_ bvX n) literal. The blocking clauses
# show the UniGen2 cell enumeration read these replies too, rather than giving up.
logfile = test.obj_dir + '/sim_bv_literals.log'
solver_log = test.obj_dir + '/solver_bv_literals.log'
test.execute(logfile=logfile,
             all_run_flags=['+verilator+solver+file+' + solver_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=bv_literals')
test.file_grep(logfile, r'NPASS=(\d+)', 16)
# Spreading reads them too, rather than giving up on its solution
test.file_grep_not(logfile, r'Solver failed while spreading')
test.file_grep(solver_log, r'^  \(assert \(not \(and .*\(= \(select q #x00000000\) +#b[01]+\)')

# The first UniGen2 sampler reply, for Packet's second call. The replies before it answer
# the first calls' solves and diversity rounds, so their count depends on the solver's models:
# the injected reply must be the one right after the sampler's push and get-value, else
# this case does not test the sampler. A value of the wrong width must not reach a
# blocking clause, and the call still passes.
logfile = test.obj_dir + '/sim_bsat_narrow.log'
solver_log = test.obj_dir + '/solver_bsat_narrow.log'
test.execute(logfile=logfile,
             all_run_flags=['+verilator+solver+file+' + solver_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=value_narrow TAMPER_AT=16')
test.file_grep(logfile, r'NPASS=(\d+)', 16)
test.file_grep(
    solver_log, r'^  \(push 1\)\n  \(check-sat\)\n< sat\n  \(get-value \( a b\)\)\n'
    r'< \(\(a #b0\) \(b #x12\)\)\n  \(pop 1\)$')
test.file_grep_not(solver_log, r'\(= a +#b0\)')

# 4 randomize calls through the diversity pin rounds, alone, from a fixed seed. A round
# the solver leaves unsettled keeps the base solution, so every call still passes; the
# count of check-sat-assuming rounds shows where each call's rounds stopped.
# Status 1 answers the check-sat sent when the session opens; status 2 is the soft
# relaxation's check of call 1, under the limit, whose model the call reads. To re-derive a
# TAMPER_AT, log the untampered +MODE=pins conversation and count the replies its mode counts.
pin_runs = [
    # Untampered: calls 1 to 4 each settle after 4 rounds: the pin of the variable conflicts,
    # and so does its check of whether it can change at all
    (None, 0, 16),
    # A solver without a resource limit spreads the same way, with no limit
    ('limit_unsupported', 0, 16),
    # Status 3: the first pin round of call 1, answered unknown, so call 1 finds its solution
    # again in a fresh session, with the soft: the random hashes conflict with the pin, so it
    # is found without them, in one more check
    ('unknown_once', 3, 14),
    # Unsat-assumptions reply 1: the first pin round of call 1, an error leaving no core, so
    # call 1 finds its solution again likewise
    ('err_assume', 1, 14),
    # Unsat-assumptions reply 1: the first pin round of call 1, naming only literals out of
    # range, likewise
    ('oor_assume', 1, 14),
    # Unsat-assumptions reply 1 on: every core names __Va0, which each call drops first anyway;
    # in the round checking whether it can change, __Va0 is no longer one of the literals, which
    # ends the rounds unsettled with nothing kept, so each call finds its solution again in a
    # fresh session, without the random hashes the pin conflicts with, in one more check each
    ('stale_assume', 1, 16),
]

for mode, at, nrounds in pin_runs:
    logfile = test.obj_dir + '/sim_pins_' + str(mode) + '.log'
    solver_log = test.obj_dir + '/solver_pins_' + str(mode) + '.log'
    # Untampered, with z3, whose resource limit the spreading checks are under
    if not mode and not shutil.which('z3'):
        continue
    test.execute(logfile=logfile,
                 all_run_flags=['+MODE=pins', '+verilator+solver+file+' + solver_log],
                 run_env=('VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                          'TAMPER=' + mode + ' TAMPER_AT=' + str(at))
                 if mode else 'VERILATOR_SOLVER="z3 --in"')
    test.file_grep(logfile, r'NPASS=(\d+)', 4)
    test.file_grep_count(solver_log, r'^  \(check-sat-assuming', nrounds)
    # Spreading checks are limited only by a solver that takes the option
    limited = r'^  \(set-option :reproducible-resource-limit [1-9]'
    if mode == 'limit_unsupported':
        test.file_grep_not(solver_log, limited)
    elif not mode:
        test.file_grep(solver_log, limited)

# A spreading check cut short ends the spreading, wherever it is made; the Verilog checks the
# values hold the constraints, and the solver's log which checks follow, as the paths differ in
# work only. Bits status 6 is the first of the one-by-one checks of the elements drawn 1, after
# the four conflicts of the round; Either status 10 is the check of a part dropped as a guess;
# Consts status 11 is the check of whether the value can change at all. No further spreading
# check follows, and the solution stands without a warning.
for mode, at, tamper in [('bits', 6, 'unknown_once'), ('either', 10, 'unknown_once'),
                         ('consts', 11, 'unknown_once'), ('consts', 11, 'unknown_twice')]:
    logfile = test.obj_dir + '/sim_cut_' + mode + '_' + tamper + '.log'
    solver_log = test.obj_dir + '/solver_cut_' + mode + '_' + tamper + '.log'
    test.execute(logfile=logfile,
                 all_run_flags=['+MODE=cut_' + mode, '+verilator+solver+file+' + solver_log],
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 'TAMPER=' + tamper + ' TAMPER_AT=' + str(at))
    test.file_grep(logfile, r'NPASS=(\d+)', 1)
    test.file_grep_not(logfile, r'Solver returned unknown')
    if tamper == 'unknown_twice':
        # The check made again answered unknown too: the solution is found again in a fresh
        # session, with the soft
        test.file_grep(solver_log, r'^< unknown\n  \(check-sat-assuming \(\)\)\n< unknown\n'
                       r'(  (?!\(check-sat)[^\n]*\n)*?  \(reset\)\n')
    else:
        # With none kept, the session is checked again once, which answers here
        test.file_grep(solver_log, r'^< unknown\n  \(check-sat-assuming \(\)\)\n< sat$')

# Cut short with none kept, and the check made again too, as the session with a check cut short
# may answer unknown to any later check: the solution is found again in a fresh session, whose
# hashed check is cut short too; then without the hashes, in a fresh session again
logfile = test.obj_dir + '/sim_cut_fresh.log'
solver_log = test.obj_dir + '/solver_cut_fresh.log'
test.execute(logfile=logfile,
             all_run_flags=['+MODE=cut_bits', '+verilator+solver+file+' + solver_log],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=unknown_thrice TAMPER_AT=6')
test.file_grep(logfile, r'NPASS=(\d+)', 1)
test.file_grep(
    solver_log, r'^< unknown\n  \(check-sat-assuming \(\)\)\n< unknown\n(  .*\n)*?  \(reset\)\n'
    r'(  .*\n)*?  \(check-sat\)\n< unknown\n(  .*\n)*?  \(reset\)\n(  .*\n)*?'
    r'  \(check-sat-assuming \(\)\)\n< sat$')

# 20 randomize calls of a wide class, alone, with a solver that does not support
# check-sat-assuming
test.execute(logfile=test.obj_dir + '/sim_wide_csa.log',
             all_run_flags=['+MODE=wide'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=csa_unsupported ')

# Check compatible soft constraints in both solve owners, also after a chunk was kept.
for phased in (0, 1):
    for kept in (0, 1):
        # Unknown to a check of the softs, under a resource limit, is a check cut short: a chunk
        # of two is halved, each soft then checked alone and kept; a soft cut short alone is
        # kept if it holds in the model of the softs kept, else checked alone again in a
        # session built again, which decides it
        soft_runs = [('none', 0, 1), ('unknown_once', 2, 1), ('unsupported_once', 2, 0)]
        if kept:
            # Status 3 kept the highest-priority soft; status 4 checks the next one.
            soft_runs.append(('unknown_once', 4, 1))
        for mode, at, expected in soft_runs:
            tag = str(phased) + '_' + str(kept) + '_' + mode + '_' + str(at)
            test.execute(logfile=test.obj_dir + '/sim_soft_' + tag + '.log',
                         all_run_flags=[
                             '+MODE=soft_unknown', '+PHASED=' + str(phased), '+KEPT=' + str(kept),
                             '+EXPECT=' + str(expected)
                         ],
                         run_env=('VERILATOR_SOLVER="' + test.t_dir +
                                  '/randomize_solver_tamper.py" TAMPER=' + mode + ' TAMPER_AT=' +
                                  str(at)) if mode != 'none' else '')

# 4 randomize calls with a variable whose rand_mode is off: an unusable value for it fails
# the call even though it is not written
for mode, npass in [(None, 4), ('frozen_value', 3)]:
    logfile = test.obj_dir + '/sim_frozen_' + str(mode) + '.log'
    test.execute(logfile=logfile,
                 all_run_flags=['+MODE=frozen'],
                 run_env=('VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                          'TAMPER=' + mode + ' TAMPER_AT=1') if mode else '')
    test.file_grep(logfile, r'NPASS=(\d+)', npass)

# With z3, whose resource limit the tamper solver cuts checks under, also untampered
Z3 = shutil.which('z3') is not None
Z3_ENV = 'VERILATOR_SOLVER="z3 --in"'

# A randomize call with a dist of an expression, alone. Status 3 answers the draw's check: cut
# short, the solution found before it stands, and the dist is warned of once. Status 4 is the
# check reading the model of the draws made before it, none: also cut short, the solution
# found before stands too, neither spread nor taken as a failure
for mode in (None, 'unknown_once', 'unknown_twice') if Z3 else ():
    logfile = test.obj_dir + '/sim_dist_' + str(mode) + '.log'
    test.execute(logfile=logfile,
                 all_run_flags=['+MODE=dist'],
                 run_env=('VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                          'TAMPER=' + mode + ' TAMPER_AT=3') if mode else Z3_ENV)
    test.file_grep(logfile, r'NPASS=(\d+)', 1)
    if mode:
        test.file_grep_count(logfile, r'Solver took too long drawing this dist', 1)
    else:
        test.file_grep_not(logfile, r'Solver took too long')
    test.file_grep_not(logfile, r'Solver failed while spreading')

# The draw made, the check of it the spreading starts from satisfied, and the spreading cut short
# with a tie of c kept (status 8), so it writes no values: those of the draw are read from a
# check of it in the session built again, the value the same call draws untampered. The model of
# the draw is not read before the spreading, which starts from it
kept = {}
# The same where the spreading's last model reply is unreadable (status 3 of the model replies):
# it writes no values either
for name, tamper in (('plain', ''), ('cut', 'TAMPER=unknown_once TAMPER_AT=8'),
                     ('unreadable', 'TAMPER=value_wide TAMPER_AT=3')) if Z3 else ():
    logfile = test.obj_dir + '/sim_dist_kept_' + name + '.log'
    solver_log = test.obj_dir + '/solver_dist_kept_' + name + '.log'
    test.execute(logfile=logfile,
                 all_run_flags=['+MODE=distkept', '+verilator+seed+2',
                                '+verilator+solver+file+' + solver_log],
                 run_env=('VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                          tamper) if tamper else Z3_ENV)
    test.file_grep(logfile, r'NPASS=(\d+)', 1)
    test.file_grep_not(logfile, r'Solver took too long')
    with open(logfile, encoding='utf-8') as fh:
        kept[name] = int(re.search(r'NPASS=1 A=([0-9a-f]+)', fh.read()).group(1), 16)
    test.file_grep_not(solver_log, r'\(assert __Vdist0\)\n  \(check-sat\)\n< sat\n  \(get-value ')
for name in ('cut', 'unreadable') if Z3 else ():
    if kept[name] != kept['plain']:
        test.error("The draw's value is lost (%s): a=%x, drawn %x" %
                   (name, kept[name], kept['plain']))

# The first trial of both dists cut short, the first dist drawn alone, the second cut short, and
# the check of the draws kept in the session built again cut short too: the first dist keeps its
# draw, written before the second was drawn, and only the second is warned of
if Z3:
    logfile = test.obj_dir + '/sim_retained.log'
    solver_log = test.obj_dir + '/solver_retained.log'
    test.execute(logfile=logfile,
                 all_run_flags=['+MODE=retained', '+verilator+solver+file+' + solver_log],
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 "TAMPER=slow_match TAMPER_MATCH='and true|(= (bvxor b #b0101010) #b1111111)|" +
                 "(= (bvxor a #b1010101) #b1111111)&~__Vdist'")
    test.file_grep(logfile, r'NPASS=(\d+)', 1)
    test.file_grep(logfile, r't_randomize_solver_reply.v:\d+:.*drawing this dist')
    test.file_grep_count(logfile, r'drawing this dist', 1)
    with open(logfile, encoding='utf-8') as fh:
        retained_a = int(re.search(r'NPASS=1 A=([0-9a-f]+)', fh.read()).group(1), 16)
    with open(solver_log, encoding='utf-8') as fh:
        pick = int(
            re.search(r'\(assert \(=> __Vdist1 \(= \(bvxor a #b1010101\) #b([01]+)\)\)\)\n'
                      r'  \(check-sat-assuming \(__Vdist1\)\)\n< sat', fh.read()).group(1), 2)
    if retained_a ^ 0x55 != pick:
        test.error("The first dist's draw is lost: a=%x, drawn a ^ 55 = %x" % (retained_a, pick))

# The draw made, then the check the spreading starts from cut short: it is made again in the
# session built again, the draw asserted again, so the call keeps the value drawn, the one the
# same call draws untampered. Cut short again, the values found before the draw stand, those of
# the solution the solver log shows first, and the dist is warned of.
drawn = {}
drawn_log = test.obj_dir + '/solver_dist_drawn_twice.log'
for name, tamper in (('plain', ''), ('once', 'TAMPER=unknown_once TAMPER_AT=4'),
                     ('twice', 'TAMPER=unknown_twice TAMPER_AT=4')) if Z3 else ():
    logfile = test.obj_dir + '/sim_dist_drawn_' + name + '.log'
    test.execute(logfile=logfile,
                 all_run_flags=['+MODE=dist', '+verilator+seed+2'] +
                 (['+verilator+solver+file+' + drawn_log] if name == 'twice' else []),
                 run_env=('VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                          tamper) if tamper else 'VERILATOR_SOLVER="z3 --in"')
    test.file_grep(logfile, r'NPASS=(\d+)', 1)
    if name == 'twice':
        test.file_grep(logfile, r'Solver took too long drawing this dist')
    else:
        test.file_grep_not(logfile, r'Solver took too long drawing this dist')
    with open(logfile, encoding='utf-8') as fh:
        drawn[name] = int(re.search(r'NPASS=1 A=([0-9a-f]+)', fh.read()).group(1), 16)
if Z3 and drawn['once'] != drawn['plain']:
    test.error("The draw's value is lost: a=%x, drawn %x" % (drawn['once'], drawn['plain']))
if Z3:
    with open(drawn_log, encoding='utf-8') as fh:
        found = int(
            re.search(r'\(get-value \( a b\)\)\n< \(\(a #b([01]+)\)', fh.read()).group(1), 2)
    if drawn['twice'] != found:
        test.error("The values found before the draw are lost: a=%x, found %x" %
                   (drawn['twice'], found))

# The sum of weighted elements drawn first, then the check drawing the two dists together cut
# short: the session built again for drawing them one by one holds the sum's values, which the
# elements keep, also over a persistent base, and in each later call only that call's
drawn_d = []
for tamper, flags in (('', []), ('TAMPER=slow_match TAMPER_AT=0 TAMPER_MATCH="(and true" ', []),
                      ('TAMPER=slow_match TAMPER_AT=0 TAMPER_MATCH="(and true" ',
                       ['+verilator+solver+persist'])):
    logfile = test.obj_dir + '/sim_prebatch_' + str(len(drawn_d)) + '.log'
    test.execute(logfile=logfile,
                 all_run_flags=['+MODE=prebatch', '+verilator+seed+5'] + flags,
                 run_env=('VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                          tamper) if tamper else '')
    with open(logfile, encoding='utf-8') as fh:
        drawn_d.append(re.search(r'D=(.*)', fh.read()).group(1))
for drawn in drawn_d[1:]:
    if drawn != drawn_d[0]:
        test.error("The sum drawn first is lost: " + drawn_d[0] + " then " + drawn)

# 200 calls of two dists of one line, the solver taking too long on the checks of b's draws,
# on those of both, on the check drawing both together, or on it only when it proposes a value
# of a's low bucket, after which the session is built again and each is drawn alone, first
# trying the value proposed: a draw made in time is still weighted, and each dist cut short is
# warned of once
# The session built again keeps the soft constraint and the resource limit, which the tamper
# solver of strict_limit takes back at each (reset), answering a check the runtime limited but
# the solver does not with an error
# The first trials checked together proposing a value of a's low bucket
A_LOW = '|'.join('(and true (= (bvxor a #x55) #x%02x)' % v for v in range(10))
for tamper, match, flags, warned in [('slow_match', '(= (bvxor b', ['+CUT_B'], 1),
                                     ('slow_match', '(= (bvxor', ['+CUT_A', '+CUT_B'], 2),
                                     ('slow_match', '(and true', [], 0),
                                     ('slow_match', A_LOW, [], 0),
                                     ('strict_limit', '(and true', [], 0)] if Z3 else []:
    logfile = test.obj_dir + '/sim_weighted_' + tamper + '_' + str(warned) + (
        '_low' if match == A_LOW else '') + '.log'
    # The tamper solver takes the options back at each (reset), as SMT-LIB 2.6 specifies
    test.execute(logfile=logfile,
                 all_run_flags=['+MODE=weighted'] + flags,
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 'TAMPER_RESET_DEFAULTS=1 TAMPER=' + tamper + ' TAMPER_AT=0 TAMPER_MATCH="' +
                 match + '"')
    if warned == 0:
        test.file_grep_not(logfile, r'Warning')
    test.file_grep(logfile, r'NPASS=(\d+)', 200)
    test.file_grep_count(logfile, r'Solver took too long drawing this dist', warned)

# Every check a call can do without, once it has a solution, is limited, as the runtime
# checks with VL_DEBUG
for mode in ('cut_consts', 'dist', 'phased', 'spread', 'weighted', 'widephase'):
    logfile = test.obj_dir + '/sim_optional_' + mode + '.log'
    test.execute(logfile=logfile, all_run_flags=['+MODE=' + mode])
    test.file_grep_not(logfile, r'Warning|Internal')

# With +verilator+solver+persist, a check of the layer's parity cut short: the session is
# built again rather than its base kept, and each call returns a solution
test.execute(logfile=test.obj_dir + '/sim_widephase.log',
             all_run_flags=['+MODE=widephase', '+verilator+solver+persist'],
             run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
             'TAMPER=slow_match TAMPER_MATCH="(bvxor ((_ extract"')
test.file_grep(test.obj_dir + '/sim_widephase.log', r'NPASS=(\d+)', 3)

# Calls after which a check the call can do without is answered unknown, as limited, with the
# tamper solver taking the limit back at each (reset) as SMT-LIB has a solver do, or answering
# unknown to every later check until a (reset) as z3 may: each call returns its solution,
# without a warning but, with every limited check unknown, that it is not spread, once. Spread
# spreads after relaxing a soft.
persist = ['+verilator+solver+persist']
for mode, flags, tamper, at, npass in [
    ('spread', [], 'unknown_limited', 0, 3),
    ('spread', persist + ['+verilator+solver+persist+check'], 'strict_limit', 0, 3),
    # The 2nd limited check: the 1st checks Spread's soft
    ('spread', persist, 'cut_poisons', 2, 3),
]:
    tag = mode + '_' + tamper + ('_persist' if flags else '')
    logfile = test.obj_dir + '/sim_' + tag + '.log'
    test.execute(logfile=logfile,
                 all_run_flags=['+MODE=' + mode] + flags,
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 'TAMPER=' + tamper + ' TAMPER_AT=' + str(at))
    test.file_grep(logfile, r'NPASS=(\d+)', npass)
    cut = 1 if tamper == 'unknown_limited' else 0
    test.file_grep_count(logfile, r'Warning', cut)
    test.file_grep_count(logfile, r'Solver took too long spreading the solution', cut)

# 8 phased randomize calls, alone, from a fixed seed. TAMPER_AT counts the phase value
# replies of the first layer of Phased or PhasedArr: 1 is the first call's, 2 the diversity
# round's that follows it. A phase value reply is pinned back to the solver, so one that does
# not answer each requested term once with a value of its sort fails the call; an unusable
# diversity reply keeps the values before it.
phased_runs = [
    (None, 0, 8),
    ('phase_bare', 1, 7),  # a pair that is not in a list
    ('phase_dup', 1, 7),  # the same variable answered twice
    ('phase_elem_bin', 2, 8),  # elements named with binary indices are the same elements
    ('phase_elem_dup', 1, 7),  # one element answered twice, in two notations
    ('phase_elem_h', 1, 7),  # element indices in #h notation
    ('phase_elem_other', 1, 7),  # an index naming no element, in place of a requested one
    ('phase_hex_h', 2, 8),  # a diversity value that is not an SMT-LIB literal
    ('phase_junk', 1, 7),  # a value that is not a literal
    ('phase_junk', 2, 8),  # the same in a diversity reply
    ('phase_narrow', 1, 7),  # a value narrower than its variable
    ('phase_narrow', 2, 8),  # the same in a diversity reply
    ('phase_partial', 2, 8),  # a diversity reply applies none of its values if one is unusable
    ('phase_short', 1, 7),  # a reply answering nothing
    ('phase_var', 1, 7),  # a variable of a later layer, in place of the requested one
    ('phase_whole_asarray', 2, 8),  # an array value that is neither a constant nor a store
    ('phase_whole_bv', 1, 8),  # indexed literals inside an array value
    ('phase_whole_bv_bad', 2, 8),  # a malformed indexed literal inside an array value
    ('phase_whole_bv_open', 2, 8),  # an indexed literal left open, bound in a let
    ('phase_whole_chain', 1, 8),  # nested lets as deep as solvers write them are a value
    ('phase_whole_compact', 1, 8),  # an array value spaced tightly is still one
    ('phase_whole_const_open', 2, 8),  # a constant array with a term after its sort
    ('phase_whole_deep', 2, 8),  # lets nested deeper than the reader's bound
    ('phase_whole_elem', 2, 8),  # an array with no element answered with narrower elements
    ('phase_whole_extra', 2, 8),  # a constant array with an extra term
    ('phase_whole_extra_store', 2, 8),  # a store with an extra term
    ('phase_whole_index', 2, 8),  # a store into an array with an index narrower than its sort
    ('phase_whole_junk', 2, 8),  # an array with no element answered by a non-array value
    ('phase_whole_let', 1, 8),  # an array value given by a let
    ('phase_whole_let_dup', 2, 8),  # a let binding one name twice
    ('phase_whole_let_empty', 2, 8),  # a let binding nothing
    ('phase_whole_let_free', 2, 8),  # a let binding a name to a term that is not a value
    ('phase_whole_let_lit', 2, 8),  # a let name that is a literal
    ('phase_whole_let_nul', 2, 8),  # a let name holding a NUL
    ('phase_whole_let_num', 2, 8),  # a let name that is a numeral
    ('phase_whole_let_quoted', 2, 8),  # a quoted let name, which is not supported
    ('phase_whole_let_reserved', 2, 8),  # a let name that is a reserved word
    ('phase_whole_let_seq', 2, 8),  # a let whose binding refers to another of its bindings
    ('phase_whole_let_sort', 2, 8),  # a let whose value is a bit-vector, not an array
    ('phase_whole_let_spare', 1, 8),  # a valid binding left unused is legal
    ('phase_whole_let_unused', 2, 8),  # a let with an unused binding that is not a value
    ('phase_whole_lines', 1, 8),  # an array value over several lines is still one
    ('phase_whole_shadow_bv', 2, 8),  # a let naming bv0, so (_ bv0 5) is no literal
    ('phase_whole_shadow_const', 2,
     8),  # a let naming const, so (as const ...) is no constant array
    ('phase_whole_shadow_store', 2, 8),  # a let naming store, so (store ...) is no store
    ('phase_whole_select', 1, 7),  # an element of an array that has none
    ('phase_whole_sort', 2, 8),  # an array with no element answered with another index sort
    ('phase_whole_store', 1, 8),  # a store into a constant array is an array value
    ('phase_whole_store_let', 1, 8),  # a store into an array a let names
    ('phase_whole_trail', 2, 8),  # an array value followed by another term
]

for mode, at, npass in phased_runs:
    logfile = test.obj_dir + '/sim_phased_' + str(mode) + '_' + str(at) + '.log'
    solver_log = test.obj_dir + '/solver_phased_' + str(mode) + '_' + str(at) + '.log'
    test.execute(logfile=logfile,
                 all_run_flags=['+MODE=phased', '+verilator+solver+file+' + solver_log],
                 run_env=('VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                          'TAMPER=' + mode + ' TAMPER_AT=' + str(at)) if mode else '')
    test.file_grep(logfile, r'NPASS=(\d+)', npass)

# Pins name each element as requested, whichever notation the reply used
test.file_grep(test.obj_dir + '/solver_phased_phase_elem_bin_2.log',
               r'^  \(assert \(= \(select w #x00000000\) #b00011\)\)')
# A rejected value is never pinned
test.file_grep_not(test.obj_dir + '/solver_phased_phase_junk_2.log', r'\(= x junk\)')
test.file_grep_not(test.obj_dir + '/solver_phased_phase_var_1.log', r'\(= y #x5\)')
test.file_grep(test.obj_dir + '/sim_phased_phase_var_1.log',
               r"Unable to parse solver's response: unknown variable")
for mode in ['phase_dup', 'phase_elem_dup']:
    test.file_grep(test.obj_dir + '/sim_phased_' + mode + '_1.log',
                   r"Unable to parse solver's response: repeated variable")
test.file_grep(test.obj_dir + '/sim_phased_phase_bare_1.log',
               r"Unable to parse solver's response: invalid S-expression")
test.file_grep(test.obj_dir + '/sim_phased_phase_short_1.log',
               r"Unable to parse solver's response: incomplete model")
for mode in [
        'phase_whole_deep', 'phase_whole_let_dup', 'phase_whole_let_empty',
        'phase_whole_let_quoted', 'phase_whole_let_reserved', 'phase_whole_trail'
]:
    test.file_grep(test.obj_dir + '/sim_phased_' + mode + '_2.log',
                   r"Unable to parse solver's response: invalid value")

test.passes()
