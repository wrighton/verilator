#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vltmt')
test.top_filename = "t/t_randomize_solver_persist.v"

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(threads=2)

# A model with threads does not keep the constraints: the same solver commands as without the
# option, so the same results
test.execute(logfile=test.obj_dir + "/sim_off.log",
             all_run_flags=["+verilator+solver+file+" + test.obj_dir + "/solver_off.log"])
test.execute(logfile=test.obj_dir + "/sim_on.log",
             all_run_flags=[
                 "+verilator+solver+persist",
                 "+verilator+solver+file+" + test.obj_dir + "/solver_on.log"
             ])
test.files_identical(test.obj_dir + "/solver_on.log", test.obj_dir + "/solver_off.log")

test.passes()
