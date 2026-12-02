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
    test.skip('No constraint solver installed')

test.compile(verilator_flags2=['--binary'])

# Elements drawn one after another take about one solver check each and nest no solver scope,
# so the checks grow linearly with the elements, and the scopes not at all
checks = []
depths = []
for elements in (250, 500, 1000):
    solver_log = f'{test.obj_dir}/solver_{elements}.log'
    test.execute(all_run_flags=[f'+elements={elements}', '+verilator+solver+file+' + solver_log])
    depth = 0
    depths.append(0)
    for command in re.findall(r'^\s*\((push|pop) ', test.file_contents(solver_log), re.MULTILINE):
        depth += 1 if command == 'push' else -1
        depths[-1] = max(depths[-1], depth)
    checks.append(len(re.findall(r'^\s*\(check-sat', test.file_contents(solver_log),
                                 re.MULTILINE)))
    if not elements <= checks[-1] <= 2 * elements:
        test.error(f'{checks[-1]} solver checks for {elements} elements')
for fewer, more in zip(checks, checks[1:]):
    if not 1.8 <= more / fewer <= 2.2:
        test.error(f'Solver checks {checks} do not double with the elements')
if len(set(depths)) != 1:
    test.error(f'Solver scope depths {depths} grow with the elements')

test.passes()
