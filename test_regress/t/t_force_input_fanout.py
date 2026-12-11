#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import re

import vltest_bootstrap

test.scenarios('vlt')

# Four times the size takes at most this much longer, where linear takes four
MAX_RATIO = 10.0
# Of runs too short to measure, the ratio says nothing
MIN_SECONDS = 0.2


def stage_times(size):
    test.compile(verilator_flags2=[
        '--timing', '--unroll-limit', '20000', '--stats', '-GN=' + str(size)
    ],
                 verilator_make_gmake=False,
                 make_main=False,
                 verilator_flags3=['--lint-only'])
    times = re.findall(r'Stage, Elapsed time \(sec\), \d+_(\S+)\s+(\S+)',
                       test.file_contents(test.stats))
    stages = [stage for stage, _ in times]
    if "wraptop" not in stages or "tristate" not in stages:
        test.error("Stages not found in " + test.stats)
    # The checks run in the stage after wrapping the top, and in tristate
    return (float(times[stages.index("wraptop") + 1][1]),
            float(times[stages.index("tristate")][1]))


small = stage_times(2048)
large = stage_times(8192)
for index, name in enumerate(("first pass", "tristate")):
    print(f"Stage of the {name}: {small[index]:.2f} s of 2048, {large[index]:.2f} s of 8192")
    if small[index] < MIN_SECONDS:
        continue
    ratio = large[index] / small[index]
    if ratio > MAX_RATIO:
        test.error(f"Stage of the {name} took {ratio:.1f} times as long of four times the size")

test.passes()
