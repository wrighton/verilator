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

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=['--stats'])

test.execute()

# A clone per object a constraint selects through or reaches first: a.ca, a.b.cb and a.b.a.ca
# into Back and into With (for both of its 'with' calls); those and a.b.a.b.cb into Deep;
# a.ca and a.b.cb into Near; and b.cb into CycA and a.ca into CycB, which declare globally
# constrained members
test.file_grep(test.stats, r'Randomize, Member object constraints cloned\s+(\d+)', 14)

test.passes()
