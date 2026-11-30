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

test.scenarios('simulator')

test.compile(verilator_flags2=['--binary', '--assert', '--coverage-user'])

test.execute(all_run_flags=["+verilator+coverage+file+" + test.obj_dir + "/coverage.dat"])

# The coverage of a cover reading the triggered state, with a pass statement or not, is that of
# the cover of the boolean
counts = dict(
    re.findall(r"\x01o\x02(\w+)\x01.*' (\d+)$", test.file_contents(test.coverage_filename), re.M))
for row in (0, 1, 2, 7, 8, 9, 11):
    for suffix in ('', '_q'):
        trig = counts.get('trig' + str(row) + suffix)
        twin = counts.get('twin' + str(row) + suffix)
        if trig is None or trig != twin:
            test.error("Coverage of trig" + str(row) + suffix + " " + str(trig) + " != " +
                       str(twin))

test.passes()
