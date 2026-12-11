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

# Bound the compile, so a slow search of the types sharing member types fails
test.timeout(60)

test.compile(verilator_flags2=["--binary", "--stats"])

test.execute()

test.file_grep(test.stats, r'Optimizations, Expand, not expanded index reads target\s+(\d+)', 34)

test.passes()
