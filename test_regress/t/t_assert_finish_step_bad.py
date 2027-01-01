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

test.top_filename = 't/t_assert_finish_step.v'

test.compile(verilator_flags2=['--binary', '--assert'])

# Each kind is reported and ends the simulation with an error, whichever process runs first
for last in ([], ['+last']):
    for kind in range(1, 25):
        log = test.obj_dir + '/run' + str(kind) + ''.join(last) + '.log'
        test.execute(all_run_flags=['+kind=' + str(kind)] + last, fails=True, logfile=log)
        if kind != 4:
            test.file_grep(
                log, r'%(Error|Fatal): t_assert_finish_step.v:\d+: Assertion failed in t|: Fails')
        test.file_grep(log, r'%Error: t/t_assert_finish_step.v:\d+: Verilog \$stop')

test.passes()
