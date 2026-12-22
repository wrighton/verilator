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

test.compile(verilator_flags2=[
    '--binary', '--hierarchical', '--assert', '--stats', "t/" + test.name + ".cpp"
],
             threads=(2 if test.vltmt else 1))

# The library has effects after the Inactive region, so is not pinned for ending the time step
test.file_grep(test.obj_dir + "/Vsub_late/sub_late.sv",
               r'^verilator_lib -module "sub_late" -effects 32\'d231$')

test.execute()

test.passes()
