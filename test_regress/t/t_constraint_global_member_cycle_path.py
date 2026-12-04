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

# The objects of a cycle of classes are merged into the solve by their own classes, each once,
# not cloned: CycA and CycB reach themselves through rand class handles (see RandDispatch)
test.file_grep(test.stats, r'Randomize, Member object constraints cloned\s+(\d+)', 0)
test.file_grep(test.stats, r'Randomize, Merged rand class handles\s+(\d+)', 6)
test.file_grep(test.stats, r'Randomize, Classes merging objects of their own class\s+(\d+)', 2)

test.passes()
