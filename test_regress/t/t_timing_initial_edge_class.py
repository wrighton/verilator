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

test.compile(verilator_flags2=['--binary', '--stats', '--x-initial-edge', '-CFLAGS', '-DVL_DEBUG'])

test.execute(all_run_flags=['+verilator+debug'])

# The class process is only resumed to evaluate its trigger when the variable changed: the
# other trigger evaluations skip it
test.file_grep_count(test.run_log_filename,
                     r'Resuming: Process waiting at \S*t_timing_initial_edge_class\.v:28\b', 13)

test.file_grep(test.stats,
               r'Timing, event controls skipping unchanged trigger evaluations\s+(\d+)', 1)

test.passes()
