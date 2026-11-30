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
test.top_filename = "t/t_sched_ico_pubrw_noinline.v"
test.golden_filename = "t/t_sched_ico_pubrw_noinline.out"

# Deferred assertions in a module that is not inlined, under -fico-public-change-detect:
# their flags have unique names, and the reports are as without the option
test.compile(
    verilator_flags2=['--binary', '--timing', '--assert', '--vpi', '-fico-public-change-detect'])

test.execute(expect_filename=test.golden_filename)

test.passes()
