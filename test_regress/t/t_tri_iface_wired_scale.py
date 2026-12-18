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

test.compile(verilator_flags2=["--binary", "--stats"])

# Each interface instance has a slot only for each driver it has, not one for each module, and
# the driver through a path not known one of its own
test.file_grep(test.stats, r'Tristate, External interface rank pairs\s+(\d+)', 3)
test.file_grep(test.stats, r'Tristate, Tristate resolved nets\s+(\d+)', 1025)

test.execute()

test.passes()
