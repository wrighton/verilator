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

test.compile(verilator_flags2=['--binary', '--assert'])

for last in ([], ['+last']):
    # Late kinds report, but do not fail
    for kind in range(101, 112):
        log = test.obj_dir + '/run' + str(kind) + ''.join(last) + '.log'
        test.execute(all_run_flags=['+kind=' + str(kind)] + last, logfile=log)
        if kind in (108, 111):
            test.file_grep_not(log, r'Later')
        else:
            test.file_grep(log, r'Late')
    # Below the limit an error does not end the simulation
    log = test.obj_dir + '/limit' + ''.join(last) + '.log'
    test.execute(all_run_flags=['+kind=2', '+verilator+error+limit+5'] + last, logfile=log)
    test.file_grep(log, r'Assertion failed in t.*: Fails')

test.passes()
