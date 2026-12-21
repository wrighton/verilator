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

test.compile(verilator_flags2=['--hierarchical', '--stats'], threads=(2 if test.vltmt else 1))

for mod in ("sub_elem_loop", "sub_elem_unrolled", "sub_elem_odd"):
    stats = f"{test.obj_dir}/V{mod}/V{mod}__stats.txt"
    test.file_grep(stats, r'Scheduling, library combo eval guard enabled\s+(\d+)', 1)
    test.file_grep(stats, r'Scheduling, library proven ICO element\s+(\d+)', 1)
for mod in ("sub_elem_noguard_cond", "sub_elem_noguard_overlap", "sub_elem_noguard_whole",
            "sub_elem_noguard_dyn", "sub_elem_noguard_part", "sub_elem_noguard_break",
            "sub_elem_noguard_other", "sub_elem_noguard_first"):
    stats = f"{test.obj_dir}/V{mod}/V{mod}__stats.txt"
    test.file_grep_not(stats, r'Scheduling, library combo eval guard enabled')
    test.file_grep_not(stats, r'Scheduling, library proven ICO element')

test.execute()

test.passes()
