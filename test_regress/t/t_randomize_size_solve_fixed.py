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

test.scenarios('vlt_all')

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=['-fno-constraint-scalar'])

solver_log = test.obj_dir + "/solver.log"
test.execute(all_run_flags=['+verilator+solver+file+' + solver_log])

with open(solver_log, encoding="utf8") as fh:
    sessions = fh.read().split("\n  (reset)\n")


# Of the sessions declaring an array's size, the size solves (size not pinned) and the final
# solves (size pinned), each with whether it spread values (declared assumptions __Va<n>)
def phases(name):
    size = '__V' + name + '_size'
    result = {'size': [], 'final': []}
    for text in sessions:
        if f'(declare-fun {size} ' in text:
            phase = 'final' if f'(= {size} (_ bv' in text else 'size'
            result[phase].append(bool(re.search(r'\(declare-fun __Va\d+ ', text)))
    return result


# A solve of fixed sizes keeps only the sizes, so it spreads nothing; the final solve does.
# A size that varies, also beside a fixed one, is spread in its size solve.
for name in ('v', 'q'):
    got = phases(name)
    if not got['size'] or any(got['size']) or not any(got['final']):
        test.error(f"{name}: size solves spread {got['size']}, final solves {got['final']}")
got = phases('mixed_free')
if not got['size'] or not all(got['size']):
    test.error(f"mixed_free: size solves spread {got['size']}")
# A size fixed only while a constraint or a state condition holds is spread in each of the 64
# free calls, which come first, and in none of the 16 fixed calls after
for name in ('toggled', 'picked'):
    got = phases(name)
    if got['size'] != [True] * 64 + [False] * 16:
        test.error(f"{name}: size solves spread {got['size']}")

test.passes()
