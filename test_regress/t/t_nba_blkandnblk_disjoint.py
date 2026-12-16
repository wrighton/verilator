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

test.compile(verilator_flags2=['--binary', '--stats'])

test.execute()

# The blocking writes of disjoint parts stay combinational
test.file_grep(test.stats, r'Active, always not combinational, writes NBA target\s+(\d+)', 0)
test.file_grep(test.stats, r'Optimizations, Active, always made combinational\s+(\d+)', 7)
# Nor is the clocked one ordered against the commit of the nonblocking assignments
test.file_grep(test.stats, r'NBA, variables with blocking writes ordered before commit\s+(\d+)', 0)

test.passes()
