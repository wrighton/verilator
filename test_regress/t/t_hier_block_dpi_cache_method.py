#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt')

# With --vpi, the combinational logic of a block runs at each evaluation, so also gets what does
# not run it, unless that evaluation is skipped
test.compile(verilator_flags2=['--binary', '--vpi', '-fhier-reuse', '--hierarchical', '--stats'])

for filename in test.glob_some(test.obj_dir + "/Vmethod_h*/Vmethod_h*__stats.txt"):
    test.file_grep(filename, r'library combinational results not reused, ')

test.execute()

test.passes()
