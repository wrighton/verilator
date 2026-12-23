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
test.top_filename = "t/t_hier_block_threads_order.v"
test.pli_filename = "t/t_hier_block_threads_order.cpp"

test.compile(verilator_flags2=[
    '--hierarchical', '--stats', '-DTEST_NAME_UNDERSCORES', test.pli_filename,
    '-CFLAGS -DVL_THREADS_SERIAL_COST=0'
],
             threads=2)

# The calls of the blocks are most of the work. Those of different blocks may run at the same
# time, so the critical path is far below the total.
stats = test.obj_dir + "/V" + test.name + "__hier.dir/V" + test.name + "__stats.txt"
total = int(test.file_grep(stats, r"MTask graph, final, total graph cost\s+(\d+)")[0])
critical = int(test.file_grep(stats, r"MTask graph, final, critical path cost\s+(\d+)")[0])
if critical * 4 > total * 3:
    test.error(f"Calls of different blocks ordered: critical path cost {critical} of {total}")

test.execute()

test.passes()
