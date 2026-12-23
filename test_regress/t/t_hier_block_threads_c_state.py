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

test.compile(verilator_flags2=[
    '--hierarchical', '--stats', '--no-threads-coarsen', test.pli_filename,
    '-CFLAGS -DVL_THREADS_SERIAL_COST=0'
],
             threads=2)

# Two blocks, with a call for the inputs, one for the clocks, and one at time zero each. An edge
# for each of these six calls and the two processes before them, and for the four other than for
# the inputs and the two processes after those. None for the block that only prints.
stats = test.obj_dir + "/" + test.vm_prefix + "__hier.dir/" + test.vm_prefix + "__stats.txt"
test.file_grep(stats, r'Scheduling, library C state ordering edges\s+(\d+)', 14)

test.execute()

test.passes()
