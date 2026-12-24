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
test.top_filename = "t/t_hier_block_stop.v"
test.pli_filename = "t/t_hier_block_stop.cpp"

test.compile(make_top_shell=False,
             make_main=False,
             verilator_flags2=[
                 '--exe', test.pli_filename, '--hierarchical', '--assert', '-DWORKERS',
                 't/t_hier_block_stop_workers.vlt', '-CFLAGS -DVL_THREADS_SERIAL_COST=0'
             ],
             threads=2)

texts = {'stop': None, 'fatal': 'Fatal in block', 'assert': 'Failed in block'}

for how, text in texts.items():
    # Each block alone, as threads run different ones, and all in the same time step
    for blocks in (1, 2, 4, 8, 15):
        filename = f"{test.obj_dir}/{how}_{blocks}.log"
        test.execute(fails=True,
                     logfile=filename,
                     all_run_flags=[f'+how={how}', f'+blocks={blocks}'])
        # The messages of all blocks, once each, and one end of the simulation
        for block in range(4):
            count = blocks >> block & 1
            test.file_grep_count(filename, rf'Block {block} ends', count)
            test.file_grep_count(filename, rf'Block {block} after', 0)
            test.file_grep_count(filename, rf'Block {block} goes on', 1 - count)
            if text:
                test.file_grep_count(filename, rf'{text} {block}', count)
        test.file_grep_count(filename, r'Verilog \$stop', 1)
        if not test.file_contents(filename).endswith("Aborting...\nExit callback\n"):
            test.error(f"{how} in blocks {blocks:#x} not ended by the main thread")

# With the error limit only $fatal ends the simulation
flags = ['+verilator+error+limit+100', '+blocks=15']
test.execute(fails=True, all_run_flags=[*flags, '+how=fatal'])
test.file_grep_count(test.run_log_filename, r'^Exit callback', 1)
test.execute(all_run_flags=[*flags, '+how=assert'])

test.passes()
