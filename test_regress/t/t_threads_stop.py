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
test.pli_filename = "t/t_hier_block_stop.cpp"

test.compile(make_top_shell=False,
             make_main=False,
             verilator_flags2=[
                 '--exe', test.pli_filename, '--assert', '-CFLAGS -DVL_THREADS_SERIAL_COST=0'
             ],
             threads=2)

for how in ('stop', 'fatal', 'assert'):
    # Each process alone, as one is in the mtask numbered 0, and all in the same time step
    for procs in (1, 2, 4, 8, 16, 31):
        filename = f"{test.obj_dir}/{how}_{procs}.log"
        test.execute(fails=True,
                     logfile=filename,
                     all_run_flags=[f'+how={how}', f'+procs={procs}'])
        if procs != 31:
            test.file_grep_count(filename, r'Process \d ends', 1)
        test.file_grep_count(filename, r'Verilog \$stop', 1)
        if not test.file_contents(filename).endswith("Aborting...\nExit callback\n"):
            test.error(f"{how} in processes {procs:#x} not ended by the main thread")

test.passes()
