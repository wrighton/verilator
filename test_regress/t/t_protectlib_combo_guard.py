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

# A library inout's update reads the inout and writes its driver in the same call
test.compile(verilator_flags2=['--hierarchical', '--stats', '-Wno-UNOPTFLAT'],
             threads=(2 if test.vltmt else 1))

test.file_grep(test.obj_dir + "/Vsub_guard/Vsub_guard__stats.txt",
               r'Scheduling, library combo eval guard enabled\s+(\d+)', 1)
test.file_grep(test.obj_dir + "/Vsub_comb/Vsub_comb__stats.txt",
               r'Scheduling, library combo eval guard enabled\s+(\d+)', 1)
test.file_grep(test.obj_dir + "/Vsub_guard_past/Vsub_guard_past__stats.txt",
               r'Scheduling, library combo eval guard enabled\s+(\d+)', 1)
for mod in ("sub_noguard_io", "sub_noguard_time", "sub_noguard_rand", "sub_noguard_iff",
            "sub_noguard_sfmt", "sub_noguard_cpure", "sub_noguard_new", "sub_noguard_member",
            "sub_noguard_public", "sub_noguard_latch", "sub_noguard_loop", "sub_noguard_return",
            "sub_noguard_strobe", "sub_noguard_export", "sub_noguard_inout", "sub_noguard_elems",
            "sub_noguard_words", "sub_noguard_real"):
    test.file_grep_not(f"{test.obj_dir}/V{mod}/V{mod}__stats.txt",
                       r'Scheduling, library combo eval guard enabled')

test.execute()

test.passes()
