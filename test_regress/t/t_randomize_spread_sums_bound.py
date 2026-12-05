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

# VL_DEBUG for the debug output of the sums drawn by runs, or not
test.compile(verilator_flags2=['--binary', '-CFLAGS -DVL_DEBUG'])

test.execute(all_run_flags=['+verilator+debugi+1'])

sim_log = test.obj_dir + '/vlt_sim.log'
# Of each call, the 12 values drawn by runs, and the 13 not, by the most counted of each value
test.file_grep_count(sim_log, r'randomize: sum of 12 values drawn by runs$', 4)
test.file_grep_count(sim_log, r'randomize: sum of 13 values not drawn by runs', 4)
test.file_grep_not(sim_log, r'randomize: sum of 13 values drawn by runs')

test.passes()
