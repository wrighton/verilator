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

test.compile(verilator_flags2=['--binary', '--hierarchical', '--assert', '--stats'],
             threads=(2 if test.vltmt else 1))

# The library ends the time step only after the Inactive region, with no side effect before it,
# so is not pinned for the side effects of the code after the #0
test.file_grep(test.obj_dir + "/Vsub_fin/sub_fin.sv",
               r'^verilator_lib -module "sub_fin" -effects 32\'d193$')
stats = test.obj_dir + "/V" + test.name + "__hier.dir/V" + test.name + "__stats.txt"
test.file_grep(stats, r'Scheduling, zero delay, logic pinned, side effect\s+(\d+)', 0)

test.execute()

test.passes()
