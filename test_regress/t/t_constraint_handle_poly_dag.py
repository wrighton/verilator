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

# Its run takes minutes and gigabytes without the dedupe, and the stats count it
test.timeout(60)

test.compile(verilator_flags2=['--stats'])

test.file_grep(test.stats, r'Randomize, Classes merging objects of their own class\s+(\d+)', 22)
# The handles of the chain and of the levels are eligible to be merged into their holder's solve
# through derived classes; the run then solves each object with its holder, which runs past the
# timeout for the 512-object chain when each solves alone
test.file_grep(test.stats,
               r'Randomize, Rand class handles eligible to merge through derived classes\s+(\d+)',
               35)

test.execute()

test.passes()
