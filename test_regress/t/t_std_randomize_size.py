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

test.compile(verilator_flags2=['-Wno-UNSATCONSTR'])

test.execute()

test.file_grep(test.run_log_filename, r"the constraints give 'q' 67108864 elements, over the")
test.file_grep(
    test.run_log_filename,
    r"t_std_randomize_size\.v:112: randomize\(\) returns 0: the constraints give 'holder\.q'")

test.passes()
