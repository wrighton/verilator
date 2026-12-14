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

test.compile(verilator_flags2=['--binary'])

if test.vlt_all:
    # A variable assigned itself is not written as such, which C++ compilers warn of
    for filename in test.glob_some(test.obj_dir + "/*.cpp"):
        test.file_grep_not(filename, r'(?<![\w>-])([\w>-]+) = \1;')

test.execute()

test.passes()
