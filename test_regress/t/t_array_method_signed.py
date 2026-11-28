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

test.compile()

if test.vlt_all:
    # Signed elements of up to 64 bits are ordered by value, without a key for each element
    files = test.glob_some(test.obj_dir + "/" + test.vm_prefix + "*.cpp")
    for method in ('min', 'max', 'sort', 'rsort'):
        test.file_grep_any(files, r'\.' + method + r'_signed<')

test.execute()

test.passes()
