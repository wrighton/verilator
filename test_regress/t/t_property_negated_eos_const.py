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

test.compile(verilator_flags2=['--binary', '--assert', '-Wno-UNDRIVEN'])

test.execute(all_run_flags=['+WP=0'])

test.file_grep_count(test.run_log_filename, r'_BAD', 0)
test.file_grep_count(test.run_log_filename, r'^EOS_TOP_INPUT$', 1)
test.file_grep_count(test.run_log_filename, r'^EOS_OUTPUT$', 1)
test.file_grep_count(test.run_log_filename, r'^EOS_ONE$', 1)
test.file_grep_count(test.run_log_filename, r'^EOS_CONCAT_HIGH$', 1)
test.file_grep_count(test.run_log_filename, r'^EOS_REPLICATE$', 1)
test.file_grep_count(test.run_log_filename, r'^EOS_TWO_BIT$', 1)

test.passes()
