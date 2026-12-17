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

test.compile(make_top_shell=False,
             make_main=False,
             verilator_flags2=[
                 "--exe", "--vpi", "--hierarchical", "-fvpi-write-invalidation", "--stats",
                 test.pli_filename
             ],
             threads=(2 if test.vltmt else 1))

# The combinational update of u_a reuses its results, with the readers of its variable only the
# VPI writes run after a write; that of u_b, keeping state, does not
test.file_grep(test.obj_dir + '/V' + test.name + '__hier.dir/V' + test.name + '__stats.txt',
               r'Optimizations, DPI import wrappers reusing results\s+(\d+)', 1)
test.file_grep_not(test.obj_dir + '/Vlib_a/Vlib_a__stats.txt',
                   r'library combinational results not reused')
test.file_grep(test.obj_dir + '/Vlib_a/Vlib_a__stats.txt',
               r"Scheduling, 'ico' VPI write epoch variables\s+(\d+)", 1)
test.file_grep(
    test.obj_dir + '/Vlib_b/Vlib_b__stats.txt',
    r'library combinational results not reused, logic run at every evaluation keeping state\s+(\d+)',
    1)

test.execute(expect_filename=test.golden_filename)

test.passes()
