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

# The drivers of A and C share one, and of B and D, but A and B none, as both write u0; and that
# of N, whose path of two names through its port is not followed, one. A2 writes uo.in1, inside
# uo, which is found, so it shares none
test.file_grep(test.stats, r'Tristate, External interface rank pairs\s+(\d+)', 2)

test.execute()

test.passes()
