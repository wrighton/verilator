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

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=['--binary', '--stats'])

# Every array of Shapes and Sums and RowsBase's, not those of Unique, BackRow, Beside, Base and
# its derived classes, RowsHolder, solved with the object it holds, and Whole
test.file_grep(test.stats, r'Randomize, scalarized arrays\s+(\d+)', 10)

test.execute()

test.passes()
