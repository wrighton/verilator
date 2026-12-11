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
test.top_filename = "t/t_timing_await_scale.v"

# Each process awaits the edge of its own bit of a vector all the triggers read, so the writes the
# gating marks must scale linearly with the number of processes
SIZES = (400, 800, 1600)
RATIO_MIN = 1.5
RATIO_MAX = 3  # Linear scaling gives 2x per doubling, quadratic gives 4x


def marks(size):
    test.compile(timing_loop=True,
                 verilator_flags2=["--timing", "--stats", "-GSize=" + str(size)],
                 verilator_make_gmake=False)
    found = re.search(r"Scheduling, 'act' gated trigger marks\s+(\d+)",
                      test.file_contents(test.stats))
    if not found:
        test.error("Mark count not found in " + test.stats)
    return int(found.group(1))


counts = [marks(size) for size in SIZES]
for small, large in zip(counts, counts[1:]):
    ratio = large / small
    if not RATIO_MIN <= ratio <= RATIO_MAX:
        test.error(f"Marks scaled by {ratio:.3f} ({small} to {large}), " +
                   f"expected {RATIO_MIN}..{RATIO_MAX}")

test.passes()
