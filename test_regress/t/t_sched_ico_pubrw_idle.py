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
test.top_filename = "t/t_sched_ico_pubrw_poke.v"
test.pli_filename = "t/t_sched_ico_pubrw_poke.cpp"

# The reader of public variables input combinational logic writes runs once after a change,
# then not in quiet evaluations
test.compile(make_top_shell=False,
             make_main=False,
             verilator_flags2=[
                 "--exe", "--vpi", "-fico-public-change-detect", test.pli_filename,
                 "-CFLAGS -DTEST_COUNT_RUNS"
             ])

test.execute()

test.file_grep(test.run_log_filename, r"input changed 0: .*\(reader ran\)")
test.file_grep_not(test.run_log_filename, r"input changed [12]: .*\(reader ran\)")
test.file_grep_not(test.run_log_filename, r"[yz] written by C\+\+ [12]: .*\(reader ran\)")

test.passes()
