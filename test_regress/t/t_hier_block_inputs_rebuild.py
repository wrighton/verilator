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

# Libraries of hierarchical blocks are not rebuilt if they exist
test.clean_objs()

first = test.obj_dir + '/first.v'
test.write_wholefile(first, '// Defines no macro yet\n')

test.compile(verilator_flags2=[
    '--hierarchical', first, test.t_dir + '/' + test.name + '/' + test.name + '_blk.v'
])

test.execute()
test.file_grep(test.obj_dir + '/vlt_sim.log', r'got=(\d+)', '23')

# An input file that no Verilation needed now defines a macro the block uses
test.write_wholefile(first, '`define TBI_REBUILD_ON\n')

test.run(logfile=test.obj_dir + '/rebuild.log',
         cmd=['make', '-C', test.obj_dir, '-f', test.vm_prefix + '_hier.mk', 'hier_build'])

test.execute(logfile=test.obj_dir + '/vlt_sim_rebuilt.log')
test.file_grep(test.obj_dir + '/vlt_sim_rebuilt.log', r'got=(\d+)', '91')

test.passes()
