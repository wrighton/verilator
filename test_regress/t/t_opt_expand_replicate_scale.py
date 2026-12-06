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

# Expanding a wide replication takes operations linear in its width, whether its copies fit in
# words or straddle them, not in its width times its copies. A ratio near 1 would mean the
# replications were no longer expanded.
SIZE_RATIO = 4
SIZE_SMALL = 64
SIZE_LARGE = SIZE_SMALL * SIZE_RATIO
RATIO_MIN = 2
RATIO_MAX = 6  # Linear scaling gives 4x, quadratic gives 16x
# Expansions of the two replications, at each place the model computes them, at either size
REPLICATES = 4


def verilation(n):
    flags = ["--stats", "--debug", "--debugi 0", "--no-debug-check", "--top-module t", f"-GN={n}"]
    test.compile(verilator_flags2=flags, make_main=False, verilator_make_gmake=False)
    test.file_cache_clear()
    test.file_grep(test.stats, r'Optimizations, Expand, pattern assign replicate\s+(\d+)',
                   REPLICATES)
    return test.op_count_read(test.stats)


test.op_count_ok(verilation(SIZE_SMALL), verilation(SIZE_LARGE), RATIO_MIN, RATIO_MAX, r'expand$')

test.passes()
