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

# A right-nested chain of 1536 logical 'and's takes about 300,000 visits
visits = int(test.file_grep(test.stats, r'Optimizations, Const and/or visits\s+(\d+)')[0])
if visits > 4096:
    test.error("Const and/or visits " + str(visits) + " over 4096")

test.passes()
