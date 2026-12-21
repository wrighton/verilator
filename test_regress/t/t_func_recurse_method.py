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

test.compile(verilator_flags2=['--dump-tree'])

# Of the methods calling each other, only the one first reached is recursive
tree = test.glob_one(test.obj_dir + "/*_width.tree")
test.file_grep(tree, r': FUNC \S+ \S+ \S+\s+first \[METHOD\] \[RECURSIVE\]')
test.file_grep_not(tree, r': FUNC \S+ \S+ \S+\s+(entry|second|third) \[METHOD\] \[RECURSIVE\]')

test.execute()

test.passes()
