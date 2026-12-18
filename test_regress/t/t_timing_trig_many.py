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

# The code awaiting each trigger grows with the triggers it awaits only, within a bound for each
# of the 131 clocks, which code of the words of all triggers for each exceeds
size = test.file_grep(test.stats, r"Size of eval, instr - 'initial', sched\s+(\d+)")
if size and int(size[0]) > 340 * 131:
    test.error("Code of the waits of " + size[0] + " instructions, above the bound of " +
               str(340 * 131))

test.execute()

test.passes()
