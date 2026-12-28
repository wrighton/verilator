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

test.compile(verilator_flags2=['--binary', '-fhier-reuse', '--hierarchical', '--vpi', '--stats'])

# The combinational update inside the block evaluates at each call, as what it reads changes
# without its inputs changing
test.file_grep(test.obj_dir + '/Vn_h/Vn_h__stats.txt',
               r'library combo eval guard refused, reads a variable written in a function')

test.execute()

test.passes()
