#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt_all')

# Classes and class packages used across files compiled each on its own, with no object of an
# incomplete type deleted
test.compile(verilator_flags2=[
    '--binary', '--vpi', '--output-split 1', '--output-split-cfuncs 1',
    '-CFLAGS -Werror=delete-incomplete'
])

test.execute()

# The symbol table header declares the class packages and includes none of their headers
test.file_grep_not(test.obj_dir + '/' + test.vm_prefix + '__Syms.h', r'#include "\w+__Vclpkg\.h"')
test.file_grep(test.obj_dir + '/' + test.vm_prefix + '__Syms.h', r'class \w+__Vclpkg;')

test.passes()
