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

test.compile(verilator_flags2=['--stats'])

# One clone of the object's constraint for each handle read, of Holder's two, and of Nested,
# FieldHolder, Inline, Two, Base, Gated, Cyclic, ModeHolder, MixHolder and the three alias
# holders
test.file_grep(test.stats, r'Randomize, Struct handle constraints cloned\s+(\d+)', 14)

test.execute(expect_filename=test.golden_filename)

test.passes()
