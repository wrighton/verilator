#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('simulator')

test.sim_time = 10000

test.compile(verilator_flags2=['--assert', '--coverage-user'])

test.execute()

# The hits of each cover count every attempt once
HITS = ((30, 96), (31, 92), (32, 96), (33, 63), (34, 96), (35, 79), (36, 135))
with open(test.coverage_filename, 'r', encoding="latin-1") as fh:
    lines = fh.readlines()
for line, count in HITS:
    hits = [entry for entry in lines if f"\x01l\x02{line}\x01" in entry]
    if len(hits) != 1 or not hits[0].rstrip().endswith(f"' {count}"):
        test.error(f"Cover of line {line} not counted {count} times: " + repr(hits))

test.passes()
