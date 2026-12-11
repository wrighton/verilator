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

# Reaching a method through a call that may be virtual reaches every method of its name, so each
# name's callers must be visited once rather than once per method: the visits scale linearly.
SIZES = (100, 200, 400)
RATIO_MIN = 1.5
RATIO_MAX = 3  # Linear scaling gives 2x per doubling, quadratic gives 4x


def visits(size):
    test.compile(timing_loop=True,
                 verilator_flags2=["--timing", "--stats", "-GSize=" + str(size)],
                 verilator_make_gmake=False)
    found = re.search(r"Scheduling, 'act' gated trigger caller visits\s+(\d+)",
                      test.file_contents(test.stats))
    if not found:
        test.error("Caller visit count not found in " + test.stats)
    return int(found.group(1))


counts = [visits(size) for size in SIZES]
for small, large in zip(counts, counts[1:]):
    ratio = large / small
    if not RATIO_MIN <= ratio <= RATIO_MAX:
        test.error(f"Caller visits scaled by {ratio:.3f} ({small} to {large}), " +
                   f"expected {RATIO_MIN}..{RATIO_MAX}")

test.compile(timing_loop=True, verilator_flags2=["--binary"])

test.execute()

test.passes()
