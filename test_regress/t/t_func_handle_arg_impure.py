#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import glob
import re

import vltest_bootstrap

test.scenarios('simulator')

# The iff event control calls a method, which Verilator evaluates through a copy and so warns
# about as a possible side effect; the test checks that it still builds and runs as before
test.compile(verilator_flags2=['--binary', '-Wno-SIDEEFFECT'])

root_files = glob.glob(test.obj_dir + "/" + test.vm_prefix + "___024root*.cpp")
if test.vlt_all and not root_files:
    test.error("No root C++ files found")


def calls(method):
    return sum(
        len(re.findall(r'__VnoInFunc_' + method + r'\(', test.file_contents(filename)))
        for filename in root_files)


# Calls of pure methods, including virtual ones with only pure overrides in the static class
# of the object called on and those deriving from it, are folded away; others are kept
for method, expected in (('plain', 0), ('pv', 0), ('rv', 1), ('visit', 2)):
    if test.vlt_all and calls(method) != expected:
        test.error("Calls of " + method + ": got " + str(calls(method)) + " expected " +
                   str(expected))

test.execute()

test.passes()
