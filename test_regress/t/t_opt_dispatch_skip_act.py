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
test.timeout(300)

# The combinational logic of what resumed processes write, in the 'act' region, tested under
# summaries; kept from being inlined into its readers
test.compile(verilator_flags2=[
    '--binary', '--timing', '--stats', '-fdispatch-skip', '-fno-gate', '-fno-dfg'
],
             threads=(2 if test.vltmt else 1))

test.execute()

if test.vlt:
    test.file_grep(test.stats, r'Scheduling, dispatch skip, \'act\' groups\s+(\d+)', 20)

test.passes()
