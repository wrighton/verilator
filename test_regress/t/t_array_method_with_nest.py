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

test.compile()

test.execute()

# Neither a clause reading only an inner clause's item.index, nor the order of signed wide
# elements, indexes the elements
for filename in test.glob_some(test.obj_dir + "/*.cpp"):
    test.file_grep_not(filename, r'(min|max|sort)_indexed')

test.passes()
