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

test.compile(make_main=False,
             verilator_flags2=[
                 '--exe', '--timing', '--vpi', '-fhier-reuse', '--hierarchical', '--stats',
                 test.pli_filename
             ])

test.file_grep(test.obj_dir + '/Vlevel/Vlevel__stats.txt',
               r'library combinational results not reused, reads what may be written unseen')
test.file_grep(test.obj_dir + '/Vlevel/Vlevel__stats.txt',
               r'library combo eval guard refused, reads what may be written unseen')
test.file_grep_not(test.obj_dir + '/Vready/Vready__stats.txt',
                   r'library combinational results not reused')

test.execute()

test.passes()
