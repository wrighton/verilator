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

# Libraries of hierarchical blocks are not rebuilt if they exist
test.clean_objs()

inputs = [
    'defs', 'vlt', 'unit', 'unit2', 'pkg', 'cls', 'ifc', 'dep', 'imp', 'mac', 'fifo', 'leaf',
    'suba', 'bind', 'a', 'subb', 'b', 'out', 'outbind'
]
test.compile(verilator_flags2=[
    '--hierarchical', '--stats', '-I' + test.t_dir + '/' +
    test.name, *[test.t_dir + '/' + test.name + '/' + test.name + '_' + i + '.v' for i in inputs]
])

test.execute()

# Total of the input files each Verilation needs (see t_hier_block_inputs_json)
test.file_grep(test.stats, r'HierBlock,\s+Input files\s+(\d+)', 34)

test.passes()
