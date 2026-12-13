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

if test.have_dev_gcov:
    test.skip("Too slow with code coverage")
if test.have_dev_asan or test.tsan:
    test.skip("Too slow with sanitizers")

SIZE_RATIO = 4
SIZE_SMALL = 100
SIZE_LARGE = SIZE_SMALL * SIZE_RATIO
MIN_RATIO = 3
MAX_RATIO = 6


def verilation(n):
    flags = ["--stats", "--debug", "--debugi 0", "--no-debug-check", f"-GN={n}"]
    test.compile(verilator_flags2=flags, make_main=False, verilator_make_gmake=False)
    test.file_cache_clear()
    # Each chain step pushes its operation through the selects once, each
    # of the 4 lanes pushes 'cancel', 'reuse', 'reuseb', 'contra' and
    # 'contrb' once
    test.file_grep(test.stats, r'Optimizations, DFG, Peephole, push bitwise through sel\s+(\d+)',
                   3 * (n - 1) + 4 * 5)
    return test.op_count_read(test.stats)


test.op_count_ok(verilation(SIZE_SMALL), verilation(SIZE_LARGE), MIN_RATIO, MAX_RATIO,
                 r'dfg-peephole$')

test.passes()
