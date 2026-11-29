#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('simulator')

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile()

test.execute()

# Each constraint item of an unsatisfiable set once, though a foreach has one per element,
# and both items on one line; a size over the limit named as the argument
for line, count in ((24, 1), (25, 1), (32, 1), (35, 1), (46, 2)):
    test.file_grep_count(
        test.run_log_filename,
        r'%Warning-UNSATCONSTR: [^\n]*t_std_randomize_size_unsat\.v:' + str(line) + r': ', count)
test.file_grep_count(test.run_log_filename, r'%Warning-UNSATCONSTR', 6)
test.file_grep(test.run_log_filename, r"the constraints give 'q' 33554432 elements")

test.passes()
