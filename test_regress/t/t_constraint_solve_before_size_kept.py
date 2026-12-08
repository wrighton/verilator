#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('simulator')

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile()

solver_log = test.obj_dir + "/solver.log"
if test.vlt_all:
    test.execute(all_run_flags=["+verilator+solver+file+" + solver_log])
else:
    test.execute()

# The solver log is read, as no result in Verilog tells which solve chose mode: its phase asks
# its value twice, so 2 per call of 20, in the solve of the sizes only
if test.vlt_all:
    with open(solver_log, "r", encoding="utf8") as fh:
        asked = fh.read().count("(get-value (mode")
    if asked != 40:
        test.error(f"Phase of mode asked {asked} values, expected 40")

test.passes()
