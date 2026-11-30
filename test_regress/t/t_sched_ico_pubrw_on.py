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
test.top_filename = "t/t_sched_ico_pubrw.v"
test.pli_filename = "t/t_sched_ico_pubrw.cpp"

# With --vpi, it also enables input change detection
test.compile(make_top_shell=False,
             make_main=False,
             verilator_flags2=[
                 "--exe", "--vpi", "--assert", "--timing", "--stats", "-fico-public-change-detect",
                 test.pli_filename, "-CFLAGS -DTEST_IN_EVERY=0",
                 "-CFLAGS -DTEST_IN_EFFECTS_EVERY=1", "-CFLAGS -DTEST_PUB_DETECT=0"
             ],
             threads=(2 if test.vltmt else 1))

test.execute()

# Every result is as without the option: the expectations are those of the logic evaluated as
# without it. The top level inputs feeding logic that does more than compute values have no
# change detection, as with --vpi it is only there for the option.
test.file_grep(test.stats, r"Scheduling, 'ico' change detect triggers\s+(\d+)", 3)
test.file_grep(test.stats, r"Scheduling, 'ico' inputs feeding hidden state reads\s+(\d+)", 4)
test.file_grep(test.stats, r"Scheduling, 'ico' public variable change detects\s+(\d+)", 23)
test.file_grep(test.stats, r"Scheduling, 'ico' time reads change detected\s+(\d+)", 3)
test.file_grep(test.stats,
               r"Scheduling, 'ico' public variables feeding hidden state reads\s+(\d+)", 19)
# Logic with effects other than computing values, such as the displays and the assertions, runs
# in each evaluation, as does the logic emitted after logic calling C++ code, which may write a
# public variable it reads
test.file_grep(test.stats,
               r"Scheduling, 'ico' logic on first iteration: not only computing\s+(\d+)", 6)
test.file_grep(test.stats,
               r"Scheduling, 'ico' public readers on first iteration: after C\+\+ calls\s+(\d+)",
               17)
test.file_grep(test.stats, r"Scheduling, 'ico' public variable writes followed\s+(\d+)", 9)
# The deferred assertions keep their triggers, and read the assertion controls through change
# detected temporaries
test.file_grep(test.stats, r"Scheduling, 'ico' deferred assertion value queues\s+(\d+)", 5)
test.file_grep(test.stats, r"Scheduling, 'ico' assertion control reads change detected\s+(\d+)", 6)
# The public variables 'ico' logic writes share a trigger
test.file_grep(
    test.stats,
    r"Scheduling, 'ico' public variables written by 'ico' logic, sharing a trigger\s+(\d+)", 5)

# Reported in each evaluation, as without the option
test.file_grep_count(test.run_log_filename, r"pubOneHot is not one-hot", 4)
test.file_grep_count(test.run_log_filename, r"pubOneHotImm is not one-hot", 4)
test.file_grep_count(test.run_log_filename, r"pubOneHotNoTime is not one-hot", 4)

# Written in each evaluation it was enabled for
test.file_grep(test.obj_dir + "/ico_bytes.out", r"^XX$")
test.file_grep(test.obj_dir + "/ico_defer_file.out", r"^XX$")

test.passes()
