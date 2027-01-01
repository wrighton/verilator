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
test.top_filename = 't/t_assert_finish_step_final.v'

test.compile(make_top_shell=False,
             make_main=False,
             verilator_flags2=['--exe', '--timing', 't/' + test.name + '.cpp'])

# As with any $finish, the main program goes on, and may ask for the error
log = test.obj_dir + '/run.log'
test.execute(logfile=log)
test.file_grep(log, r'Assertion failed in TOP.t: Immediate')
test.file_grep(log, r'Assertion failed in TOP.t: Concurrent')
test.file_grep(log, r'Final, cyc=4\ngotError=1 errorCount=2 gotFinishError=1\nEnd of main')

# Or stop on it
log = test.obj_dir + '/run_stop.log'
test.execute(all_run_flags=['+stop'], fails=True, logfile=log)
test.file_grep(log,
               r'gotFinishError=1\n%Error: t/t_assert_finish_step_final.v:\d+: Verilog \$stop')
test.file_grep_not(log, r'End of main')

# Not an error below the limit
log = test.obj_dir + '/run_limit.log'
test.execute(all_run_flags=['+stop', '+verilator+error+limit+5'], logfile=log)
test.file_grep(log, r'gotError=0 errorCount=2 gotFinishError=0\nEnd of main')

test.passes()
