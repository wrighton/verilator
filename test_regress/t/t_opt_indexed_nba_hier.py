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
test.top_filename = "t/t_opt_indexed_nba.v"
test.sim_time = 5000
test.clean_objs()

test.compile(verilator_flags2=['--hierarchical', '--stats', '-findexed-nba'])

test.execute()

test.file_grep(test.glob_one(test.obj_dir + "/Vtracker*/Vtracker*__stats.txt"),
               r'Optimizations, Active, indexed NBA lanes\s+(\d+)', 128)

test.passes()
