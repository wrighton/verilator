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

# The order of 100 blocks and the 100 processes after them is through one MTask doing nothing, as
# without coarsening it is not merged into another
stats = test.obj_dir + "/" + test.vm_prefix + "__hier.dir/" + test.vm_prefix + "__stats.txt"
test.file_grep(stats, r'MTask graph, empty MTasks kept\s+(\d+)', 1)

test.execute()

test.passes()
