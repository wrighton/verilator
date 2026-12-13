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

# Without DFG, which would rewrite some of these first
test.compile(verilator_flags2=["--binary", "-fno-dfg", "--stats"])

# The terms with bits still in range are optimized
if test.vlt_all:
    test.file_grep(test.stats, r'Optimizations, Const bit op reduction\s+[1-9]')

test.execute()

test.passes()
