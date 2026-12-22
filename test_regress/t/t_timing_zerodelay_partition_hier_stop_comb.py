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

# The $finish of combinational logic of inputs ends the time step before the Inactive region
test.file_grep(test.obj_dir + "/Vsub_comb/sub_comb.sv",
               r'^verilator_lib -module "sub_comb" -effects 32\'d35$')
# That of combinational logic of what a nonblocking assignment writes ends it after
test.file_grep(test.obj_dir + "/Vsub_post/sub_post.sv",
               r'^verilator_lib -module "sub_post" -effects 32\'d65$')
# What a nonblocking assignment also changes may trigger it before or after
test.file_grep(test.obj_dir + "/Vsub_mix/sub_mix.sv", r'^verilator_lib -module "sub_mix"$')

test.execute()

test.passes()
