#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vltmt')

# Run even these few statements in parallel
test.compile(verilator_flags2=['--binary', '--hierarchical', '-CFLAGS -DVL_THREADS_SERIAL_COST=0'],
             threads=4)

# The failure ends the simulation with an error, neither lost nor in a hang
for i in range(5):
    log = test.obj_dir + '/run' + str(i) + '.log'
    test.execute(fails=True, logfile=log)
    test.file_grep(log, r'Assertion failed in t.u_checks.a: Fails')
    test.file_grep(log, r'%Error: t/t_hier_block_assert_finish.v:\d+: Verilog \$stop')

test.passes()
