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
test.top_filename = "t/t_assert_action_reactive_dead.v"

test.compile(verilator_flags2=['--assert', '--dump-tree', '--dump-tree-json', '--no-json-ids'])

# The pending counts of the actions run in the Reactive region are marked so, and their reads
# are not ordered
test.file_grep(test.glob_one(test.obj_dir + "/*_assert.tree"),
               r'VAR .*__VassertAction_Pending.* \[IGNRD\] \[ASSERTPEND\]')
test.file_grep(test.glob_one(test.obj_dir + "/*_assert.tree.json"),
               r'"ignoreSchedWrite":true,"ignoreSchedRead":true,"isAssertActionPending":true')

test.passes()
