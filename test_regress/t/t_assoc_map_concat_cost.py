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

test.compile(v_flags2=["t/" + test.name + ".cpp"])

# Each splice is run alone, so that its peak memory is measured from the same start
for flags in (['+direct'], ['+cond'], ['+cond', '+else'], []):
    test.execute(all_run_flags=flags)

test.passes()
