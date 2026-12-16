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

# Not split, so both assignments stay in the same procedure
test.compile(verilator_flags2=[
    '--binary', '--stats', '-fno-split', '--dump-tree', '--dump-tree-json', '--no-json-ids'
])

test.execute()

# The commit of an NBA in the same procedure is ordered after it already, so needs no edge
test.file_grep(test.stats, r'NBA, variables with blocking writes ordered before commit\s+(\d+)', 0)

# The NBA in the task is marked so, before inlining
test.file_grep(test.glob_one(test.obj_dir + "/*_task.tree"), r'ASSIGNDLY .* \[INTASK\]')
test.file_grep(test.glob_one(test.obj_dir + "/*_task.tree.json"), r'"inTask":true')

test.passes()
