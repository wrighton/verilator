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
test.top_filename = "t/t_protectlib_combo_guard_timing.v"

test.compile(verilator_flags2=['-fhier-reuse', '--hierarchical', '--timing', '--stats'],
             threads=(2 if test.vltmt else 1))

# Processes waiting on the clock and inputs alone let the model using the library reuse the
# results of the combinational update, which then needs no guard
for mod in ("sub_tguard_edge", "sub_tguard_wait", "sub_tguard_change", "sub_tguard_task",
            "sub_tguard_disable", "sub_tguard_comb", "sub_tguard_nba"):
    test.file_grep_not(f"{test.obj_dir}/V{mod}/V{mod}__stats.txt", r'results not reused')
# Nor one with a fork the runtime synchronizes
test.file_grep_not(f"{test.obj_dir}/Vsub_tnoguard_fork/Vsub_tnoguard_fork__stats.txt",
                   r'not reused')
for mod in ("sub_tnoguard_forever", "sub_tnoguard_dynamic"):
    test.file_grep(f"{test.obj_dir}/V{mod}/V{mod}__stats.txt",
                   r'library combinational results not reused, suspendable logic\s+(\d+)', 1)
for mod in ("sub_tnoguard_fork", "sub_tnoguard_forever", "sub_tnoguard_dynamic"):
    test.file_grep_not(f"{test.obj_dir}/V{mod}/V{mod}__stats.txt",
                       r'Scheduling, library combo eval guard enabled')

test.execute()

test.passes()
