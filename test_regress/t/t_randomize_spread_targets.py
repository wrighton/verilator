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

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile()

log = test.obj_dir + "/solver.log"
test.execute(all_run_flags=['+verilator+solver+file+' + log])

# Tied to values their constraints allow, few members and elements conflict, each costing a
# check: the solves of the 4 calls of Top, then of the 3 of Big, each after a reset
with open(log, encoding="utf8") as fh:
    sessions = re.split(r'^\s*\(reset\)', fh.read(), flags=re.M)
checks = [len(re.findall(r'^\s*\(check-sat', session, re.M)) for session in sessions]
if len(checks) < 8:
    test.error("Solves " + str(checks))
for count in checks[1:5]:
    if count > 400:
        test.error("Top solve took " + str(count) + " checks")
for count in checks[5:8]:
    if count > 10:
        test.error("Big solve took " + str(count) + " checks")

test.passes()
