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

N_SMALL = 256
N_LARGE = N_SMALL * 4
MAX_RATIO = 1.25


def lookups_of(n):
    test.compile(verilator_flags2=['--timing', '--stats', f'-GN={n}'],
                 make_main=False,
                 verilator_make_gmake=False)
    # Read anew, as test.file_contents() keeps the contents of the first compile
    with open(test.stats, 'r', encoding="utf8") as fh:
        stats = fh.read()
    found = re.search(r'Force, continuously assigned part lookups\s+(\d+)', stats)
    if not found:
        test.error("Lookups not found in " + test.stats)
    return int(found.group(1))


# Each release looks up its part among the continuously assigned parts of its variable once per
# selection of the part, so the lookups grow as the releases, not as the releases times the
# drivers. This bounds the number of lookups, not their cost.
small = lookups_of(N_SMALL)
large = lookups_of(N_LARGE)
if large > small * (N_LARGE / N_SMALL) * MAX_RATIO:
    test.error(f"Lookups grew faster than the releases: {small} for {N_SMALL}, " +
               f"{large} for {N_LARGE}")

test.compile(verilator_flags2=['--binary', f'-GN={N_SMALL}'])

test.execute()

test.passes()
