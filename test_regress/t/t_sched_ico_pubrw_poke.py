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
test.pli_filename = "t/t_sched_ico_pubrw_poke.cpp"

# The values are as without -fico-public-change-detect (t_sched_ico_pubrw_poke_off): C++ code
# writing a public variable that input combinational logic writes is overwritten at the next
# evaluation
test.compile(make_top_shell=False,
             make_main=False,
             verilator_flags2=[
                 "--exe", "--vpi", "--stats", "-fico-public-change-detect", test.pli_filename
             ],
             threads=(2 if test.vltmt else 1))

test.execute(expect_filename=test.golden_filename)

test.file_grep(
    test.stats,
    r"Scheduling, 'ico' public variables written by 'ico' logic, sharing a trigger\s+(\d+)", 2)

test.passes()
