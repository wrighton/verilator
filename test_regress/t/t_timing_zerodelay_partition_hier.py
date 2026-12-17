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

test.compile(verilator_flags2=['--binary', '--hierarchical', '--stats'],
             threads=(2 if test.vltmt else 1))

stats = test.obj_dir + "/V" + test.name + "__hier.dir/V" + test.name + "__stats.txt"
test.file_grep(stats, r"Scheduling, zero delay, logic pinned to 'act'\s+(\d+)", 0)
test.file_grep(stats, r'Scheduling, zero delay, logic pinned, side effect\s+(\d+)', 0)
test.file_grep(stats, r'Scheduling, zero delay, logic pinned, VPI-public access\s+(\d+)', 0)
# The library containing another records no public variables of it
test.file_grep(test.obj_dir + "/Vsub_pure/sub_pure.sv",
               r'^verilator_lib -module "sub_pure" -effects 32\'d1$')

test.execute()

test.passes()
