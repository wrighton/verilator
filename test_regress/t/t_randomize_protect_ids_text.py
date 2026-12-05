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

test.compile(verilator_flags2=["--protect-ids", "--protect-key SECRET_KEY", "--dump-tree"])

# The text is built in variables marked as constraint text, the only ones protected as text
test.file_grep(test.glob_one(test.obj_dir + "/*_final.tree"), r'\[SOLVERTEXT\]')

test.execute()

# No name of a variable of a constraint, all named secret_*, is left in the code
for filename in test.glob_some(test.obj_dir + "/*.cpp") + test.glob_some(test.obj_dir + "/*.h"):
    test.file_grep_not(filename, r'secret_')

test.passes()
