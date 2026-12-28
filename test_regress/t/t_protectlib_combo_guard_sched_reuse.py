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
test.top_filename = "t/t_protectlib_combo_guard_sched.v"

test.compile(
    verilator_flags2=['-fhier-reuse', '--hierarchical', '--timing', '--assert', '--stats'],
    threads=(2 if test.vltmt else 1))

# Without observed logic the model using the library reuses the combinational results instead
for mod in ("sub_sguard_plain", "sub_sguard_nba"):
    test.file_grep_not(f"{test.obj_dir}/V{mod}/V{mod}__stats.txt", r'results not reused')
for mod in ("sub_sguard_pass", "sub_sguard_cover"):
    test.file_grep(f"{test.obj_dir}/V{mod}/V{mod}__stats.txt",
                   r'Scheduling, library combo eval guard enabled\s+(\d+)', 1)
for mod in ("sub_snoguard_array", "sub_snoguard_struct", "sub_snoguard_iface",
            "sub_snoguard_renba"):
    test.file_grep_not(f"{test.obj_dir}/V{mod}/V{mod}__stats.txt",
                       r'Scheduling, library combo eval guard enabled')

test.execute()

test.passes()
