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

# The target of the failed assignment, as the failing process reads it afterwards
for which in range(6):
    test.execute(fails=True,
                 all_run_flags=['+W=' + str(which)],
                 expect_filename=test.golden_filename)
    test.files_identical(test.obj_dir + '/values_' + str(which) + '.log',
                         test.t_dir + '/' + test.name + '_values' + str(which) + '.out')

# An assignment of the right size, of elements of the same type
test.execute(all_run_flags=['+W=6'])
test.files_identical(test.obj_dir + '/values_6.log', test.t_dir + '/' + test.name + '_values6.out')

test.passes()
