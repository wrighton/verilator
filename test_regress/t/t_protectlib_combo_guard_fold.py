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

test.compile(verilator_flags2=[
    '--hierarchical', '--stats', '-Wno-UNOPTFLAT', '-Wno-ALWCOMBORDER', '--x-assign', 'fast'
],
             threads=(2 if test.vltmt else 1))

GUARD = r'Scheduling, library combo eval guard enabled\s+(\d+)'
test.file_grep(test.obj_dir + "/Vsub_fold/Vsub_fold__stats.txt", GUARD, 1)
test.file_grep(test.obj_dir + "/Vsub_fold/Vsub_fold__stats.txt",
               r'Scheduling, library proven ICO element\s+(\d+)', 1)
for mod in ("sub_nf_cross", "sub_nf_shift", "sub_nf_mod3", "sub_nf_overlap", "sub_nf_before",
            "sub_nf_offset", "sub_nf_wide", "sub_nf_counter"):
    test.file_grep_not(f"{test.obj_dir}/V{mod}/V{mod}__stats.txt", GUARD)

test.execute()

test.passes()
