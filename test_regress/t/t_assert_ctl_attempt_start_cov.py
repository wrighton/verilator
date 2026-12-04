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
test.top_filename = "t/t_assert_ctl_attempt_start.v"
test.sim_time = 10000

test.compile(verilator_flags2=['--assert', '--timing', '--coverage-user', '-Wno-ASYNCABORT'])

test.execute(all_run_flags=["+verilator+coverage+file+" + test.obj_dir + "/coverage.dat"])

# The coverage of a cover counts its matching attempts, whatever the pass action controls
expects = dict(
    re.findall(r'^COVEXP (\w+) (\d+)$', test.file_contents(test.run_log_filename), re.M))
if len(expects) != 1:
    test.error("Missing COVEXP lines")
for name, count in expects.items():
    test.file_grep(test.coverage_filename, r"\x01o\x02" + name + r"\x01.*' (\d+)$", int(count))

test.passes()
