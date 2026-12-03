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

N_SMALL = 4096
N_LARGE = N_SMALL * 4
MAX_RATIO = 1.25


def stats_of(n):
    test.compile(verilator_flags2=['--timing', '--stats', f'-GN={n}'],
                 make_main=False,
                 verilator_make_gmake=False)
    # Read anew, as test.file_contents() keeps the contents of the first compile
    with open(test.stats, 'r', encoding="utf8") as fh:
        return fh.read()


def stat(stats, name):
    found = re.search(re.escape(name) + r'\s+(\d+)', stats)
    if not found:
        test.error(f"'{name}' not found in " + test.stats)
    return int(found.group(1))


# Only the selected element is observed, so the code checking the inputs does not grow with the
# array, and the force has one trigger besides the delays'
NBA_SIZE = "Size of eval, instr - 'nba', emitc"
small = stat(stats_of(N_SMALL), NBA_SIZE)
large_stats = stats_of(N_LARGE)
large = stat(large_stats, NBA_SIZE)
if large > small * MAX_RATIO:
    test.error(f"'{NBA_SIZE}' grew with the array: {small} for {N_SMALL} elements, " +
               f"{large} for {N_LARGE}")
if stat(large_stats, "Scheduling, 'act' sense triggers") != 2:
    test.error("Expected 2 'act' sense triggers in " + test.stats)

test.compile(verilator_flags2=['--binary', f'-GN={N_LARGE}'])

test.execute()

test.passes()
