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

# A guard against a hang; the many sums held at 0 are solved in seconds
test.timeout(120 if not test.have_dev_asan else 240)

test.compile(verilator_flags2=['--stats', '-Wno-UNSATCONSTR'])

# The sums are also made of the elements' low bits
test.file_grep(test.stats, r'Optimizations, Constraint sums of narrower values\s+(\d+)', 9)
# Each addition of a sum is only as wide as the largest total it can reach
test.file_grep(test.stats,
               r'Optimizations, Constraint sum additions narrower than the sum\s+(\d+)', 526)
# A sum over elements of values widened to its width adds the values
test.file_grep(test.stats, r'Optimizations, Constraint reduction sums of narrower terms\s+(\d+)',
               5)

test.execute()

test.passes()
