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

test.compile(verilator_flags2=['--binary', '--assert', '--stats'])

# One process runs the pending actions of a module
test.file_grep(test.stats, r'Assertions, Reactive action runners\s+(\d+)', 1)
# The pending counts pass only from the evaluations to that process, so are no ordering vertex
test.file_grep(test.stats, r'Scheduling, ordering variable vertices\s+(\d+)', 46)

test.execute()

test.passes()
