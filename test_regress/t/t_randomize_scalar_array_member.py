#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt')

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=['--stats'])

solver_log = test.obj_dir + '/solver.log'
test.execute(all_run_flags=['+verilator+solver+file+' + solver_log])

# The arrays of the merged objects, of the holder, and those the holder selects through them
test.file_grep(test.stats, r'Randomize, scalarized arrays\s+(\d+)', 9)
# Of elements wider than 64 bits too
test.file_grep(solver_log, r'\(declare-fun m_in\.wide__Vs00000005 \(\) \(_ BitVec 1024\)\)')
# A reduced array too, by the object and through its handle
test.file_grep(solver_log, r'\(declare-fun m_in\.red__Vs00000003 \(\) \(_ BitVec 8\)\)')

# So no solve declares an array
test.file_grep_not(solver_log, r'\(Array ')

test.passes()
