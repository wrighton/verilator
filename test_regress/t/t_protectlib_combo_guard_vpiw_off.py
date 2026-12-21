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
test.top_filename = "t/t_protectlib_combo_guard_vpiw.v"
test.pli_filename = "t/t_protectlib_combo_guard_vpiw.cpp"

test.compile(make_main=False,
             verilator_flags2=['--exe', '--vpi', '--hierarchical', '--stats', test.pli_filename],
             threads=(2 if test.vltmt else 1))

# Without the count of writes through the VPI, no register keeps the guard on
for mod in ("sub_vpiw", "sub_vpiw_force", "sub_vpiw_cpp", "sub_vpiw_task", "sub_vpiw_write",
            "sub_vpiw_sense"):
    test.file_grep_not(f"{test.obj_dir}/V{mod}/V{mod}__stats.txt",
                       r'Scheduling, library combo eval guard enabled')

test.execute()

test.passes()
