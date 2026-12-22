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

# The library inside ends the time step before the Inactive region, and so does the one
# containing it
test.file_grep(test.obj_dir + "/Vsub_outer/sub_outer.sv",
               r'^verilator_lib -module "sub_outer" -effects 32\'d35$')
stats = test.obj_dir + "/V" + test.name + "__hier.dir/V" + test.name + "__stats.txt"
test.file_grep(stats, r'Scheduling, zero delay, logic pinned, ends time step\s+(\d+)', 2)

test.execute()

test.passes()
