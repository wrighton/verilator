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

# Many waits call a method with many overrides through the base class: each method called finds
# its overrides once, so the call targets found scale linearly
SIZES = (100, 200, 400)
RATIO_MIN = 1.5
RATIO_MAX = 3  # Linear scaling gives 2x per doubling, quadratic gives 4x
LARGE = 4000


def targets(size):
    test.compile(verilator_flags2=["--timing", "--stats", "-GSize=" + str(size)],
                 verilator_make_gmake=False)
    # Read afresh, as the file contents the harness returns are cached by name
    with open(test.stats, 'r', encoding="utf8") as fh:
        stats = fh.read()
    found = re.search(r"Scheduling, 'act' gated trigger computation call targets\s+(\d+)", stats)
    if not found:
        test.error("Call target count not found in " + test.stats)
    return int(found.group(1))


counts = [targets(size) for size in SIZES]
for small, large in zip(counts, counts[1:]):
    ratio = large / small
    if not RATIO_MIN <= ratio <= RATIO_MAX:
        test.error(f"Call targets scaled by {ratio:.3f} ({small} to {large}), " +
                   f"expected {RATIO_MIN}..{RATIO_MAX}")
large_count = targets(LARGE)
if large_count > 2 * LARGE:
    test.error(f"{large_count} call targets at size {LARGE}, expected at most {2 * LARGE}")

test.compile(verilator_flags2=["--binary"])

test.execute()

test.passes()
