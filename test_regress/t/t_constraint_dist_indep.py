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
    test.skip('No constraint solver installed')

# VL_DEBUG for the debug output of the dists drawn in part by weight
test.compile(verilator_flags2=['--binary', '-CFLAGS -DVL_DEBUG', f't/{test.name}.cpp'])

run_flags = ['+verilator+quiet', '+verilator+wno+unsatconstr+1', '+verilator+rand+sampler+default']
test.execute(all_run_flags=run_flags, expect_filename=test.golden_filename)

# The dists whose draws the solver checks cut short, of the debug output
test.execute(all_run_flags=run_flags + ['+verilator+debugi+1'])
sim_log = test.obj_dir + '/vlt_sim.log'
cut = set(
    re.findall(rf'{test.name}\.v:(\d+): DIST weighting limited: (.*)$',
               test.file_contents(sim_log), re.MULTILINE))
if cut != {(line, 'sampling limit reached') for line in ('41', '59', '73', '132', '137')}:
    test.error(f'Unexpected dists cut short: {sorted(cut)}')

test.passes()
