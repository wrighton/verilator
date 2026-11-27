#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt', 'vltmt')

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(threads=2 if test.vltmt else -1)
solver_log = test.obj_dir + '/solver.log'
test.execute(
    check_finished=True,
    all_run_flags=['+verilator+solver+file+' + solver_log, '+verilator+rand+sampler+default'])
# The 4-bit rand_mode(0) associative array is named, its elements pinned, in QF_ABV in the scalar
# solve-before session, and read by a random key through its keys.
test.file_grep(
    solver_log, r'(?s)\(set-logic QF_ABV\)(?:(?!\(reset\)).)*'
    r'\(declare-fun state_arr \(\) \(Array \(_ BitVec 32\) \(_ BitVec 4\)\)\)\s+'
    r'\(assert \(= \(select state_arr #x[0-9a-f]+\) #b[01]{4}\)\)'
    r'(?:(?!\(reset\)).)*\(__Vrd_state_arr idx ')
# A soft-only 5-bit one likewise; a plain scalar phased solve keeps QF_ABV.
test.file_grep(
    solver_log, r'(?s)\(set-logic QF_ABV\)(?:(?!\(reset\)).)*'
    r'\(declare-fun state_arr \(\) \(Array \(_ BitVec 32\) \(_ BitVec 5\)\)\)\s+'
    r'\(assert \(= \(select state_arr #x[0-9a-f]+\) #b[01]{5}\)\)'
    r'(?:(?!\(reset\)).)*\(__Vrd_state_arr soft_idx ')
test.file_grep(solver_log, r'(?s)\(set-logic QF_ABV\)(?:(?!\(reset\)).)*\(declare-fun plain_v ')
# Repeated default sampling reaches a UniGen2 transaction reading the state array, which keeps
# a restricted logic
test.file_grep(
    solver_log, r'(?s)\(set-option :produce-models true\)'
    r'(?:(?!\(reset\)|:produce-unsat-assumptions).)*'
    r'\(set-logic QF_[A-Z]+\)(?:(?!\(reset\)).)*'
    r'\(define-fun (__Vt\d+) \(\(\?i \(_ BitVec 32\)\)\) \(_ BitVec 7\) '
    r'\(ite \(bvult \?i \(_ bv[0-9]+ 32\)\) \(ite \(= \(\(_ extract [0-9]+ [0-9]+\) \?i\) #b1\) '
    r'(?:(?!\(reset\)).)*\(\1 idx\)')
test.file_grep_not(solver_log,
                   r'(?s)\(set-logic (?!ALL\))[^)]*\)(?:(?!\(reset\)).)*\(as const \(Array ')

test.passes()
