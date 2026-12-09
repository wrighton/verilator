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

test.scenarios('simulator')

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile()

solver_log = test.obj_dir + "/solver.log"
test.execute(all_run_flags=['+verilator+solver+file+' + solver_log])

# Each enum tie fits, rather than conflicting alone and being split down to bits
with open(solver_log, encoding="utf8") as fh:
    checks = len(re.findall(r'^  \(check-sat', fh.read(), re.M))
if checks < 50 or checks > 600:
    test.error("Solver checks: " + str(checks))

# Totals of signed elements, each of an unsigned enum's values only by wrapping
test.execute(all_run_flags=['+wrap'])

test.passes()
