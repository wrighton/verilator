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

# Output before the Inactive region is still a side effect
test.file_grep(test.obj_dir + "/Vsub_disp/sub_disp.sv",
               r'^verilator_lib -module "sub_disp" -effects 32\'d195$')
# What an input also changes may trigger the $finish before or after it
test.file_grep(test.obj_dir + "/Vsub_mix/sub_mix.sv", r'^verilator_lib -module "sub_mix"$')

test.execute()

test.passes()
