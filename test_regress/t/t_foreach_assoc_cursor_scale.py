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

test.scenarios('simulator')

# A loop cannot keep the C++ library's checked iterators (_GLIBCXX_DEBUG, which -runtime-debug
# defines), so steps by index
if re.search(
        r'-runtime-debug|_GLIBCXX_DEBUG', ' '.join([
            *test.driver_verilator_flags,
            os.environ.get('CPPFLAGS', ''),
            os.environ.get('CXXFLAGS', '')
        ])):
    test.skip("Checked iterators step by index")
if test.tsan:
    test.skip("CPU time under ThreadSanitizer is not comparable")

test.compile()

# Catches each step costing time growing with the size of the array. A CPU time limit, so set
# after compiling, as the compilers' processes would inherit it.
test.timeout(4)

test.execute()

test.passes()
