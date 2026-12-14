#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import os
import re

import vltest_bootstrap

test.scenarios('vlt')

# Sanitizer and debug compiler stack frames are larger, so recursion along
# the long dataflow path, as in Dfg itself, overflows
if (test.have_dev_asan or test.tsan
        or re.search(r'--debug(\s|$)', ' '.join(test.driver_verilator_flags))
        or os.environ.get('VERILATOR_BIN', '').endswith('_dbg')):
    test.skip("Too deep with sanitizers or the debug compiler")

# Run with the default stack limit, as later passes recurse along expressions
test.compile(verilator_flags2=['--binary', '--no-unlimited-stack', '--stats'])

test.file_grep(test.stats,
               r'Optimizations, DFG, Regularize, temporaries introduced for depth\s+(\d+)', 40)

test.execute()

test.passes()
