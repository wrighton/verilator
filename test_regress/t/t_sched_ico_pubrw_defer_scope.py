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
test.pli_filename = "t/t_sched_ico_pubrw_defer_scope.cpp"

# The reports are as without -fico-public-change-detect (t_sched_ico_pubrw_defer_scope_off)
test.compile(make_top_shell=False,
             make_main=False,
             verilator_flags2=[
                 "--exe", "--vpi", "--assert", "--timing", "--stats", "--dump-tree",
                 "--dump-tree-json", "--no-json-ids", "-fico-public-change-detect",
                 test.pli_filename
             ],
             threads=(2 if test.vltmt else 1))

test.execute(expect_filename=test.golden_filename)

test.file_grep(test.stats, r"Scheduling, 'ico' deferred assertion value queues\s+(\d+)", 2)

test.passes()
