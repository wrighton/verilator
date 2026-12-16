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

test.compile(
    verilator_flags2=['--binary', '--stats', '--dump-tree', '--dump-tree-json', '--no-json-ids'])

test.execute()

test.file_grep(test.stats, r'NBA, variables with blocking writes ordered before commit\s+(\d+)', 1)
# The variable is marked so for V3Order
test.file_grep(test.glob_one(test.obj_dir + "/*_delayed.tree"), r'VAR .* t__DOT__v .*\[BLKNBA\]')
test.file_grep(test.glob_one(test.obj_dir + "/*_delayed.tree.json"), r'"blkAndNba":true')

test.passes()
