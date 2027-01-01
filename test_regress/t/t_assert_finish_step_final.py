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

test.compile(verilator_flags2=['--binary', '--coverage'])

# All failures of the time step are reported, and the final blocks run, before it ends with an error
test.execute(all_run_flags=['+verilator+coverage+file+' + test.coverage_filename],
             fails=True,
             logfile=test.run_log_filename)

test.file_grep(test.run_log_filename, r'Assertion failed in t: Immediate')
test.file_grep(test.run_log_filename, r'Assertion failed in t: Concurrent')
test.file_grep(test.run_log_filename,
               r'Final, cyc=4\n(.*\n)*%Error: t/t_assert_finish_step_final.v:')
test.file_grep(test.coverage_filename, r't_assert_finish_step_final.v')

test.passes()
