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

test.scenarios('vlt', 'vltmt')
if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(threads=2 if test.vltmt else -1)
solver_log = test.obj_dir + '/solver.log'
test.execute(check_finished=True, all_run_flags=['+verilator+solver+file+' + solver_log])
# The arrays use QF_ABV in each solve: the held associative array named with its elements pinned,
# and the held fixed-size array alone read through a table of its values
test.file_grep(
    solver_log, r'(?s)\(set-logic QF_ABV\)(?:(?!\(reset\)).)*\(assert '
    r'.*?\(set-logic QF_ABV\)(?:(?!\(reset\)).)*'
    r'\(declare-fun a \(\) \(Array \(_ BitVec 32\) \(_ BitVec 4\)\)\)\s+'
    r'\(assert \(= \(select a #x00000000\) #b0011\)\)'
    r'.*?\(set-logic QF_ABV\)(?:(?!\(reset\)).)*\(define-fun __Vt'
    r'.*?\(set-logic QF_ABV\)(?:(?!\(reset\)).)*\(assert ')
test.file_grep_not(solver_log,
                   r'(?s)\(set-logic (?!ALL\))[^)]*\)(?:(?!\(reset\)).)*\(as const \(Array ')
# cvc5, which takes constant arrays only with its experimental arrays option, is given it
# before each logic for them; another solver, as z3, is given nothing more
with open(solver_log, 'r', encoding='utf8') as fh:
    log = fh.read()
if re.search(r'< \(:name "cvc5"\)', log):
    test.file_grep_not(solver_log, r'(?<!\(set-option :arrays-exp true\)\n)  \(set-logic ALL\)')
else:
    test.file_grep_not(solver_log, r'\(set-option :arrays-exp')

test.passes()
