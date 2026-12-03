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

solver_file = test.obj_dir + "/solver.smt2"

test.compile()

test.execute(all_run_flags=["+verilator+solver+file+" + solver_file])

# Of many softs, the text of each is sent once, in its definition, and named elsewhere
defined = []
others = []
with open(solver_file, 'r', encoding="utf8") as fh:
    for line in fh:
        m = re.match(r'\s*\(define-fun __Vsoft\S+ \(\) \(_ BitVec 1\) (.*)\)$', line)
        if m:
            defined.append(m.group(1))
        elif not line.startswith('<'):
            others.append(line)
if len(defined) < 72:
    test.error("Softs not named, defined " + str(len(defined)))
resent = sum(1 for text in set(defined) for line in others if text in line)
if resent:
    test.error("Soft text sent again " + str(resent) + " times")

# The checks that some of the softs left can hold stop after two
with open(solver_file, 'r', encoding="utf8") as fh:
    calls = fh.read().split("\n  (reset)\n")
rounds = max(len(re.findall(r'^  \(assert \(or false', call, re.M)) for call in calls)
if rounds > 2:
    test.error("Checks that softs left can hold: " + str(rounds) + " in a call")

test.passes()
