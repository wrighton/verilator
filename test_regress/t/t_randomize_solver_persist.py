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


def run(name, flags):
    logfile = test.obj_dir + "/sim_" + name + ".log"
    solver = test.obj_dir + "/solver_" + name + ".log"
    test.execute(logfile=logfile, all_run_flags=flags + ["+verilator+solver+file+" + solver])
    test.file_grep_not(logfile, r'Internal')
    with open(logfile, 'r', encoding='latin-1') as fh:
        hashes = re.findall(r'HASH (-?\d+)', fh.read())
    with open(solver, 'r', encoding='latin-1') as fh:
        text = fh.read()
    return hashes, len(re.findall(r'^  \(reset\)$', text, re.M)), '(:name "Z3")' in text


_, resets_off, is_z3 = run("off", [])
hashes_on, resets_on, _ = run("on", ["+verilator+solver+persist"])
hashes_again, _, _ = run("again", ["+verilator+solver+persist"])
_, resets_check, _ = run("check", ["+verilator+solver+persist+check"])

# The base is kept with z3 only
if is_z3:
    # The same seed gives the same results run to run, with far fewer solver resets
    if hashes_on != hashes_again:
        test.error("Persistent runs differ: " + str(hashes_on) + " " + str(hashes_again))
    if resets_on * 4 > resets_off:
        test.error("Resets with the base kept: " + str(resets_on) + " of " + str(resets_off))
    # Checking each solve keeps the base too
    if resets_check != resets_on:
        test.error("Resets with the base checked: " + str(resets_check) + " not " + str(resets_on))

test.passes()
