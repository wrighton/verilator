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

test.pli_filename = "t/t_vpi_force_array.cpp"

test.compile(v_flags2=["--savable", "--vpi", test.pli_filename], save_time=500)

test.execute(check_finished=False, all_run_flags=['+save_time=500', '+verilator+rand+reset+2'])

if not os.path.exists(test.obj_dir + "/saved.vltsv"):
    test.error("Saved.vltsv not created")

test.execute(all_run_flags=['+save_restore=1', '+verilator+rand+reset+2'])

test.passes()
