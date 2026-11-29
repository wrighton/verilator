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

test.compile(verilator_flags2=['--assert --stats'], verilator_make_gmake=False)

test.file_grep(test.stats, r'Assertions, NFA boolean sequence operators lowered\s+(\d+)', 3584)
test.file_grep(test.stats, r'Assertions, NFA boolean sequence operator visits\s+(\d+)', 7178)

# The chains as lowered without balancing take 9207 reductions
reductions = int(test.file_grep(test.stats, r'Optimizations, Const bit op reduction\s+(\d+)')[0])
if reductions > 64:
    test.error("Const bit op reductions " + str(reductions) + " over 64")

test.passes()
