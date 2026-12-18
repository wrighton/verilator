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

test.compile()

# Catches the solves working on the variables' whole width. A CPU time limit of each process, the
# solver's too, so set after compiling, as the compilers' processes would inherit it.
test.timeout(15 if not test.have_dev_asan else 45)

solver_log = test.obj_dir + "/solver.log"
test.execute(
    all_run_flags=['+verilator+wno+unsatconstr+1', '+verilator+solver+file+' + solver_log])

# Each bounded variable is declared by the bits its bounds leave: a member object's too, by its
# bounds of the call, which leave the low 2 bits of TOP - 1000 to TOP - 997, then the low 1101
# bits of TOP - 2 to TOP + 1
for bits in [2, 1101]:
    test.file_grep(solver_log, r'\(declare-fun s\.x__Vub \(\) \(_ BitVec ' + str(bits) + r'\)\)')
for name in ['x', 'a', 's.x']:
    test.file_grep(solver_log,
                   r'\(declare-fun ' + re.escape(name) + r'__Vub \(\) \(_ BitVec 5\)\)')

test.passes()
