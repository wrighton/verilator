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
                 '--exe', '--vpi', '-fhier-reuse', '--hierarchical', '--stats', test.pli_filename
             ])

for name in ('flat', 'flat_rw'):
    test.file_grep(test.obj_dir + '/V' + name + '/V' + name + '__stats.txt',
                   r'library combinational results not reused, reads a variable C code may write')

test.execute()

test.passes()
