#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import os
import time

import vltest_bootstrap

test.scenarios('vlt_all')
test.top_filename = "t/t_array_index_oob_nested.v"
# Without DFG, which otherwise shares the nested selects of the continuous assignment
test.timeout(120)

start = time.time()
test.compile(verilator_flags2=["--binary", "-fno-dfg"])

# Linear in the nesting depth, not doubling at each level; of this run's files only
size = sum(
    os.path.getsize(filename) for filename in test.glob_some(test.obj_dir + "/*.cpp")
    if os.path.getmtime(filename) >= start)
if size > 500000:
    test.error("Generated C++ too large: " + str(size) + " bytes")

test.execute()

test.passes()
