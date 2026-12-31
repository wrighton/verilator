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
test.top_filename = "t/t_constraint_dist_if_foreach.v"

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=['--stats'])

test.execute()

# A guard of every element of a foreach is written once, not per element
test.file_grep(test.stats, r'Optimizations, Constraint guards named for all elements\s+(\d+)', 17)

test.passes()
