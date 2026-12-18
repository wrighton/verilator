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

test.compile(verilator_flags2=['--binary', '--assert', '--no-stop-fail', '--stats'])

test.file_grep(test.stats, r'Assertions, negated sequences failing at end of simulation\s+(\d+)', 10)

test.execute()

# Actions of one time step run in no defined order (IEEE 1800-2023 4.7)
test.files_identical_sorted(test.run_log_filename, test.golden_filename, is_logfile=True)

# None fails at the end of attempts started with the fail action off
test.execute(all_run_flags=['+off_at_start'])
test.file_cache_clear()
test.file_grep_not(test.run_log_filename, r'\[28\]')

# None fails at the end once killed
test.execute(all_run_flags=['+kill'])
test.file_cache_clear()
test.file_grep_not(test.run_log_filename, r'\[28\]')
test.execute(all_run_flags=['+control_kill'])
test.file_cache_clear()
test.file_grep_not(test.run_log_filename, r'\[28\]')

# Nor with assertions off
test.execute(all_run_flags=['+verilator+noassert'])
test.file_cache_clear()
test.file_grep_not(test.run_log_filename, r'\[28\]')

# All do, of attempts started with it on
test.execute(all_run_flags=['+off_after'])
test.file_cache_clear()
test.files_identical_sorted(test.run_log_filename, test.golden_filename, is_logfile=True)

test.passes()
