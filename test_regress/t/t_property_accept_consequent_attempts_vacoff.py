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
test.top_filename = "t/t_property_accept_consequent_attempts.v"

test.compile(verilator_flags2=[
    '--binary', '--timing', '--assert', '--coverage-user', '-Wno-ASYNCABORT', '-DVACUOUS_OFF'
])

test.execute(all_run_flags=["+verilator+coverage+file+" + test.obj_dir + "/coverage.dat"])

# $assertvacuousoff changes no coverage
counts = dict(
    re.findall(r"\x01o\x02(\w+)\x01.*' (\d+)$", test.file_contents(test.coverage_filename), re.M))
expects = dict(re.findall(r'^COVEXP (\w+) (\d+)$', test.file_contents(test.run_log_filename),
                          re.M))
if len(expects) != 9:
    test.error("Missing COVEXP lines")
for name, count in expects.items():
    for cover in (name, name + '_q'):
        if counts.get(cover) != count:
            test.error(f"Cover {cover} counted {counts.get(cover)}, expected {count}")

test.passes()
