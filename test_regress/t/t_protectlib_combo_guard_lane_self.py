#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt')
test.top_filename = "t/t_protectlib_combo_guard_lane.v"

# Libraries reading what they did not define first keep state between evaluations
test.compile(verilator_flags2=[
    '--hierarchical', '--stats', '-Wno-UNOPTFLAT', '-Wno-ALWCOMBORDER', '-Wno-MULTIDRIVEN',
    '-Wno-LATCH', '--x-assign', 'fast', '-fno-inline-funcs-eager', '+define+T_SELF'
])

for mod in ("sub_nl_cross", "sub_nl_prev", "sub_nl_before", "sub_nl_alias", "sub_nl_accum",
            "sub_nl_cond"):
    test.file_grep_not(f"{test.obj_dir}/V{mod}/V{mod}__stats.txt",
                       r'Scheduling, library combo eval guard enabled')

test.passes()
