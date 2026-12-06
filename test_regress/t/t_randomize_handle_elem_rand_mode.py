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

test.scenarios('vlt_all')

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile()

solver_log = test.obj_dir + "/solver.log"
test.execute(all_run_flags=["+verilator+solver+file+" + solver_log])

# The solver log is read, as no result in Verilog tells a field the solve keeps from one it never
# sees: the field of an element off in the first 10 calls, merged with the others of its array but
# read by no constraint of the holder, is a variable of the solves of the last 10 calls only, the
# others of all 20. It is declared whole, or with the bits its bound leaves it.
with open(solver_log, "r", encoding="utf8") as fh:
    log = fh.read()
off = len(re.findall(r'declare-fun b\.ro\.2\.f\.value(__Vub)? ', log))
on = len(re.findall(r'declare-fun b\.ro\.1\.f\.value(__Vub)? ', log))
if on != 20 or off != 10:
    test.error(
        f"Solves declaring the fields of elements on {on} and off {off}, expected 20 and 10")

test.passes()
