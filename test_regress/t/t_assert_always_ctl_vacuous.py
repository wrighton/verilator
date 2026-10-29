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
test.top_filename = "t/t_assert_always_ctl.v"

test.compile(verilator_flags2=['--assert', '--coverage-user', '--stats', '-DT_VACUOUS_OFF'])

test.file_grep(test.stats, r'Assertions, NFA constant operands of an always folded\s+(\d+)', 77)

test.execute()

test.passes()
