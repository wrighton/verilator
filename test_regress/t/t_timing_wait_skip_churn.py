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

test.compile(verilator_flags2=['--binary', '-CFLAGS', '-DVL_DEBUG'])

test.execute(all_run_flags=['+verilator+debug'])

# The wait stops skipping as what it reads changes at each step, and tries skipping again later
test.file_grep(test.run_log_filename, r'Evaluating trigger at each step at')
test.file_grep(test.run_log_filename, r'Skipping trigger evaluations again')

test.passes()
