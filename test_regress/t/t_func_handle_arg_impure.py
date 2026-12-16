#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import glob

import vltest_bootstrap

test.scenarios('simulator')

test.compile(verilator_flags2=['--binary'])

# Calls of pure methods, including virtual ones with only pure overrides, are folded away
root_files = glob.glob(test.obj_dir + "/" + test.vm_prefix + "___024root*.cpp")
if not root_files:
    test.error("No root C++ files found")
for filename in root_files:
    test.file_grep_not(filename, r'__VnoInFunc_(plain|pv)\(')
# The calls that must be kept are emitted
test.file_grep_any(root_files, r'__VnoInFunc_visit\(')

test.execute()

test.passes()
