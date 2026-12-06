#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

# Counts the trigger evaluations of Verilator, which debug builds tell
test.scenarios('vlt_all')

test.compile(threads=1 if test.vlt else 2,
             verilator_flags2=["--binary", "--stats", test.pli_filename, "-CFLAGS", "-DVL_DEBUG"])

test.execute()

test.file_grep(test.stats, r'Timing, event controls on interface events through handles\s+(\d+)',
               1)

test.passes()
