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
    '--hierarchical', '--stats', '-Wno-UNOPTFLAT', '-Wno-ALWCOMBORDER', '-Wno-MULTIDRIVEN',
    '-Wno-LATCH', '--x-assign', 'fast', '-fno-inline-funcs-eager'
],
             threads=(2 if test.vltmt else 1))

GUARD = r'Scheduling, library combo eval guard enabled\s+(\d+)'
test.file_grep(test.obj_dir + "/Vsub_lane/Vsub_lane__stats.txt", GUARD, 1)
test.file_grep(test.obj_dir + "/Vsub_lane/Vsub_lane__stats.txt",
               r'Scheduling, library proven ICO lane definition\s+(\d+)')
for mod in ("sub_nl_short", "sub_nl_after", "sub_nl_part", "sub_nl_dup", "sub_nl_rewrite",
            "sub_nl_xwrite"):
    test.file_grep_not(f"{test.obj_dir}/V{mod}/V{mod}__stats.txt", GUARD)

test.execute()

test.passes()
