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

test.compile(
    verilator_flags2=['--binary', '--no-threads-coarsen', '-CFLAGS -DVL_THREADS_SERIAL_COST=0'],
    threads=2)

# The last run has both accesses at once, so is repeated, as two reports only sometimes interleave
for which in [0, 1] + [2] * 20:
    test.execute(fails=True,
                 all_run_flags=['+W=' + str(which)],
                 expect_filename=test.golden_filename)
    test.file_grep(test.obj_dir + '/out_' + str(which) + '.log', r'^Written before$')

test.passes()
