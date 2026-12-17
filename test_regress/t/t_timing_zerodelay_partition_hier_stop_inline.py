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

# A sensitivity reading the time or a random number keeps the effects unknown
for sub in ['sub_time', 'sub_rand']:
    test.file_grep(test.obj_dir + "/V" + sub + "/" + sub + ".sv",
                   r'^verilator_lib -module "' + sub + r'"$')
# A sensitivity reading only inputs does not
test.file_grep(test.obj_dir + "/Vsub_gate/sub_gate.sv",
               r'^verilator_lib -module "sub_gate" -effects 32\'d35$')

test.execute()

test.passes()
