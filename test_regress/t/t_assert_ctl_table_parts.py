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

# 50 // 14 (a call per row) = 3 rows per function, so 40 rows take 14 parts
test.compile(verilator_flags2=['--binary', '--assert', '--stats', '--output-split-cfuncs 50'],
             threads=2 if test.vltmt else 1)
test.execute()
test.file_grep(test.stats, r'Assertions, Scoped table entries\s+(\d+)', 40)
test.file_grep(test.stats, r'Assertions, Scoped table parts\s+(\d+)', 14)

test.passes()
