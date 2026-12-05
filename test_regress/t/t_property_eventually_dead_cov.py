#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('simulator')
test.top_filename = "t/t_property_eventually_dead.v"

test.compile(verilator_flags2=[
    '--assert', '--timing', '--coverage-user', '--dump-tree', '--dump-tree-json'
])

test.execute(all_run_flags=["+verilator+coverage+file+" + test.obj_dir + "/coverage.dat"])

# The s_eventually whose outcome the property does not use are marked so
test.file_grep_any(test.glob_some(test.obj_dir + "/*_assertnfa.tree"), r'EVENTUALLY.*\[UNUSED\]')
test.file_grep_any(test.glob_some(test.obj_dir + "/*_assertnfa.tree.json"), r'"unused":true')

test.passes()
