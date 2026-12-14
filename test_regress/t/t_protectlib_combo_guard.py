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

test.compile(verilator_flags2=['--hierarchical', '--stats'],
             threads=(2 if test.vltmt else 1))

test.file_grep(test.obj_dir + "/Vsub_guard/Vsub_guard__stats.txt",
               r'Scheduling, library combo eval guard enabled\s+(\d+)', 1)
test.file_grep(test.obj_dir + "/Vsub_comb/Vsub_comb__stats.txt",
               r'Scheduling, library combo eval guard enabled\s+(\d+)', 1)
for mod in ("sub_noguard_io", "sub_noguard_time", "sub_noguard_rand", "sub_noguard_iff",
            "sub_noguard_sfmt"):
    test.file_grep_not(f"{test.obj_dir}/V{mod}/V{mod}__stats.txt",
                       r'Scheduling, library combo eval guard enabled')

test.execute()

test.passes()
