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

test.sim_time = 2100

# Four blocks of two threads each run at once, more than --threads
test.compile(verilator_flags2=[
    '--hierarchical', '--hierarchical-threads 8', '-CFLAGS -DVL_THREADS_SERIAL_COST=0'
],
             threads=2,
             context_threads=8)

test.execute()

test.passes()
