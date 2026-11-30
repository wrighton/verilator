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

# it and cfg of ItemFirst, CfgFirst and DerivedHolder, it of TwoCfgs, whose c1 and c2 its
# constraint selects, cfg of HolderRead, b of Chain, whose a its constraint selects, g, a and b
# of GuardsSeq, r and cfg of ExprSeq, and s and cfg of SelfGuardSeq; Selected's constraints
# select its handles
test.file_grep(test.stats, r'Randomize, Rand class handles coupled by state reads\s+(\d+)', 16)

test.passes()
