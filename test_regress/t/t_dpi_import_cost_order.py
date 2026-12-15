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

test.compile(v_flags2=["t/" + test.name + ".cpp", "--stats"], threads=(2 if test.vltmt else 1))

# Both profiled costs are counted in full, including the one above INT_MAX
nba_sched = int(test.file_grep(test.stats, r"Size of eval, instr - 'nba', sched\s+(\d+)")[0])
if nba_sched < 33000000000 or nba_sched >= 33010000000:
    test.error(f"Unexpected nba sched instr count: {nba_sched}")

if test.vltmt:
    total = int(test.file_grep(test.stats, r"MTask graph, final, total graph cost\s+(\d+)")[0])
    critical = int(
        test.file_grep(test.stats, r"MTask graph, final, critical path cost\s+(\d+)")[0])
    # The costlier import's MTask cost is normalized to 10,000,000, the import that
    # is 10 times cheaper keeps 1,000,000, and the other MTasks cost almost nothing.
    if total < 11000000 or total >= 11001000:
        test.error(f"Unexpected MTask total graph cost: {total}")
    if critical < 10000000 or critical >= 11000000:
        test.error(f"Unexpected MTask critical path cost: {critical}")

test.execute()

test.passes()
