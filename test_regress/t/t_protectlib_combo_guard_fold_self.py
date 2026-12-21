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
test.top_filename = "t/t_protectlib_combo_guard_fold.v"

# Libraries reading a bit they did not give a constant first keep state between evaluations
test.compile(verilator_flags2=[
    '--hierarchical', '--stats', '-Wno-UNOPTFLAT', '-Wno-ALWCOMBORDER', '--x-assign', 'fast',
    '+define+T_SELF'
])

for mod in ("lib_no_constant", "lib_one_bit", "lib_condition", "lib_whole", "lib_old_value",
            "lib_old_shifted"):
    test.file_grep_not(f"{test.obj_dir}/V{mod}/V{mod}__stats.txt",
                       r'Scheduling, library combo eval guard enabled')

test.passes()
