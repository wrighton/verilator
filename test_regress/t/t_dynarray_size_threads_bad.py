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
values = [
    r"^a '\{'h1, 'h2, 'h3, 'h4, 'h5\}$",
    r"^b '\{'h6, 'h7, 'h8, 'h9, 'ha\}$",
    r"^n '\{'\{'h7, 'h7, 'h7\}, '\{'h8, 'h8, 'h8\}\}$",
    r"^seen '\{'h0, 'h0, 'h0\}$",
    r"^w 5 6$",
    r"^m 0$",
    r"^r '\{'hb, 'hc, 'hd, 'he\}$",
    r"^e '\{'\{'h1, 'h1, 'h1\}, '\{'h2, 'h2, 'h2\}, '\{'h3, 'h3, 'h3\}\}$",
]

for which, value in enumerate(values):
    test.execute(fails=True,
                 all_run_flags=['+W=' + str(which)],
                 expect_filename=test.golden_filename)
    test.file_grep(test.obj_dir + '/values_' + str(which) + '.log', value)

test.passes()
