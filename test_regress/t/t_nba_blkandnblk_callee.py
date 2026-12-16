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

test.compile(verilator_flags2=[
    '--binary', '--stats', '-Wno-BLKANDNBLK', '-Wno-MULTIDRIVEN', test.t_dir + "/" + test.name +
    ".cpp"
])

test.execute()

# Ordered: callee_inline's x and callee_flagged's x; none kept from being combinational
test.file_grep(test.stats, r'NBA, variables with blocking writes ordered before commit\s+(\d+)', 2)
test.file_grep(test.stats, r'Active, always not combinational, writes NBA target\s+(\d+)', 0)

test.passes()
