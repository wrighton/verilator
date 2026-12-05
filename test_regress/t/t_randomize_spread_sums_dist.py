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

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=['--binary', '--stats', '--constraint-array-limit', '512'])

test.file_grep(test.stats, r'Optimizations, Randomize spreading sums\s+(\d+)', 29)
test.file_grep(test.stats, r'Optimizations, Randomize spreading sums of constants\s+(\d+)', 27)
# The conditions on state alone whose branches are described: Guarded's, Mixed's, and
# GuardedOff's of an element, but none of GuardedOff's others nor GuardedNull's
test.file_grep(test.stats, r'Optimizations, Randomize spreading conditions\s+(\d+)', 3)

test.execute()

# The drawn values are of a model the spreading reads
test.file_grep_not(test.run_log_filename, r'Solver failed while spreading')

test.passes()
