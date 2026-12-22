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

# Output after the library's own NBA region is ordered as output running either way
test.file_grep(test.obj_dir + "/Vsub_fin/sub_fin.sv",
               r'^verilator_lib -module "sub_fin" -effects 32\'d35$')
# An immediate assertion reads the assertion controls before the Inactive region
test.file_grep(test.obj_dir + "/Vsub_assert/sub_assert.sv",
               r'^verilator_lib -module "sub_assert" -effects 32\'d129$')

test.execute()

test.passes()
