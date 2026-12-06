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

test.compile(verilator_make_gmake=False, verilator_flags2=['--stats'])

# One search of the constraint for the references to the sizes: one for each conjunct would
# count 1001
test.file_grep(test.stats, r'Randomize, Constraint size reference scans\s+(\d+)', 1)

test.passes()
