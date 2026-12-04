#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt')

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=["--protect-ids", "--protect-key SECRET_KEY"])

test.execute()

# No such name is left in the randomizer's strings, as its own or renamed
for filename in test.glob_some(test.obj_dir + "/*.cpp"):
    test.file_grep_not(filename, r'__Vsmt_(?!PS)')
    test.file_grep_not(filename, r'(hard|write_var)\(.*\b(Int|Array|Bool|bv5)\b')

test.passes()
