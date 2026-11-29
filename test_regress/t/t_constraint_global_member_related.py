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

# Each member object's constraint is cloned once into each class randomizing it: bar.c into
# Qux, m.c into WithHolder, e.c into ElemsHolder, mid.in.c into Outer, st.sc into StatHolder,
# a.ca and a.b.cb into Top, b.cb into A, a.ca into B
test.file_grep(test.stats, r'Randomize, Member object constraints cloned\s+(\d+)', 9)

test.passes()
