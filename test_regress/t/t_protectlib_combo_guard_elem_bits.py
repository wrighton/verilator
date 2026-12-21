#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt_all')

# Keep the bits of each vector together, so the input logic writes and reads single bits
test.compile(verilator_flags2=['--hierarchical', '--stats', '-fno-bitblast', '-fno-dfg'],
             threads=(2 if test.vltmt else 1))

for mod in ("sub_bits_cond", "sub_bits_else", "sub_bits_loop"):
    stats = f"{test.obj_dir}/V{mod}/V{mod}__stats.txt"
    test.file_grep(stats, r'Scheduling, library combo eval guard enabled\s+(\d+)', 1)
    test.file_grep(stats, r'Scheduling, library proven ICO element\s+(\d+)', 1)
for mod in ("sub_bits_noguard_prior", "sub_bits_noguard_cond", "sub_bits_noguard_multi"):
    stats = f"{test.obj_dir}/V{mod}/V{mod}__stats.txt"
    test.file_grep_not(stats, r'Scheduling, library combo eval guard enabled')
    test.file_grep_not(stats, r'Scheduling, library proven ICO element')

test.execute()

test.passes()
