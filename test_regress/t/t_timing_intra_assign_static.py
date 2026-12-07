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

# With the tree dumps, to check which delayed assignments keep their processes suspendable
test.compile(verilator_flags2=['--binary', '--stats', '--dump-tree', '--dump-tree-json'])

test.execute()

# The clock, the checker and the processes still suspendable, not those kept static
test.file_grep(test.stats, r'Timing, suspendable processes\s+(\d+)', 13)
# From the inlined task
for filename in test.glob_some(test.obj_dir + "/*_task.tree"):
    test.file_grep(filename, r'ASSIGNDLY .*\[KEEPSUSP\]')
for filename in test.glob_some(test.obj_dir + "/*_task.tree.json"):
    test.file_grep(filename, r'"keepsSuspendable":true')
# From the processes split, as dumped after the first splitting
test.file_grep(
    sorted(test.glob_some(test.obj_dir + "/*_split.tree"))[0], r'ASSIGNDLY .*\[KEEPSUSP\]')

test.passes()
