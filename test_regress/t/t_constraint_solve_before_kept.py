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

solver_file = test.obj_dir + "/solver.smt2"
CALLS = 350

test.compile()

test.execute(all_run_flags=["+verilator+solver+file+" + solver_file])

# One problem built for each randomize(), whatever its layers, besides the session's first
# probe
with open(solver_file, 'r', encoding="utf8") as fh:
    builds = sum(1 for line in fh if line.lstrip().startswith("(set-logic"))
if builds > CALLS + 1:
    test.error("Problems built: " + str(builds) + " for " + str(CALLS) + " calls")

test.passes()
