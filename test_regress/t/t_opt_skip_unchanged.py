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

test.compile(verilator_flags2=['--stats', '-Wno-UNOPTTHREADS'])

test.file_grep(test.stats,
               r'Scheduling, large combinational processes skipped if unchanged\s+(\d+)', 4)
test.file_grep(
    test.stats, r'Scheduling, large combinational processes always run, '
    r'results written other than by processes\s+(\d+)', 1)

test.execute()

# The process with $display runs for each change
last = None
for line in test.file_contents(test.run_log_filename).splitlines():
    if line.startswith('comb '):
        last = line.split()[1]
    elif line.startswith('seq ') and line.split()[1] != last:
        test.error('Not printed: ' + line)

test.passes()
