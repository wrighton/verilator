#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import os

import vltest_bootstrap

test.scenarios('vltmt')
test.top_filename = "t/t_hier_block_workers_param.v"

# Use the threads for each evaluation, so that too many blocks at once abort
test.compile(verilator_flags2=[
    "--hierarchical", "-DTEST_NAME_UNDERSCORES", "-CFLAGS -DVL_THREADS_SERIAL_COST=0"
],
             threads=4)

# Each block has the threads given for its module, and its wrapper tells the parent so
blocks = test.glob_some(test.obj_dir + "/V*/V*__Syms.h")
if len(blocks) != 4:
    test.error(f"Expected 4 blocks, found {len(blocks)}")
for filename in blocks:
    blockdir = os.path.dirname(filename)
    prefix = os.path.basename(blockdir)
    test.file_grep(f"{blockdir}/{prefix}.cpp", r'::threads\(\) const \{ return (\d+); \}', 2)
    test.file_grep(f"{blockdir}/{prefix[1:]}.sv",
                   r'hier_workers -hier-dpi "\w+_seq_update" -workers 16\'d(\d+)', 2)

test.execute()

test.passes()
