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
test.top_filename = test.obj_dir + "/t_disable_block_scale.v"

# A large process disabling its own block from many places, lowered in time linear in its size
N = 20000
with open(test.top_filename, 'w', encoding="utf8") as fh:
    fh.write("module t;\n  int x;\n  int y;\n  initial begin : blk\n    #1;\n")
    for k in range(N):
        if k % 10 == 0:
            fh.write("    if (x == %d) disable blk;\n" % (k + 1))
        else:
            fh.write("    y = y + %d;\n" % (k % 7))
    fh.write("  end\nendmodule\n")

test.compile(verilator_flags2=['--timing', '--stats'], verilator_make_gmake=False)

# The block is searched for deferred reports once, not at each of its disables
test.file_grep(test.stats, r'Link jump, blocks searched for deferred reports\s+(\d+)', 1)

test.passes()
