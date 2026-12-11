#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt_all')

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=['--stats'])

test.execute(all_run_flags=['+verilator+seed+5'])

# One definition per class of the test but FuncDef's, whose function reads x, and GatedSum's,
# whose constraint holds only while its array keeps its size, and none of a variable read
# through a handle
test.file_grep(test.stats, r'Optimizations, Randomize variables defined by others\s+(\d+)', 29)

# Spread, the variables of a cycle (Cycle2's x and y, AliasCycle's x and copy, HandleCycle's
# and HandleBare's x and y), not Prod's x, nor Offset's x and product, and Toggled's x only in
# the call with its definition off
solver_log = test.obj_dir + '/solver_spreads.log'
test.execute(logfile=test.obj_dir + '/sim_spreads.log',
             all_run_flags=['+SPREADS', '+verilator+solver+file+' + solver_log])
spread = r'^  \(assert \(= __Va\d+ \(= '
test.file_grep_count(solver_log, spread + r'x ', 5)
test.file_grep_count(solver_log, spread + r'y ', 3)
test.file_grep_count(solver_log, spread + r'product ', 0)
test.file_grep_count(solver_log, spread + r'copy ', 1)

test.passes()
