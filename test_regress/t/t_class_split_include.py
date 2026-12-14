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

# Each file is compiled on its own, and the classes and symbol table, with the VPI registration of
# public class members, are split into several, so each file must include the class headers it needs,
# and delete no object of a class it has not included
test.compile(verilator_flags2=[
    '--binary', '--vpi', '--output-split 1', '--output-split-cfuncs 1',
    '-CFLAGS -Werror=delete-incomplete'
],
             make_flags=['VM_PARALLEL_BUILDS=1'])

test.execute()

# The symbol table header, which every file includes, includes no class header
test.file_grep_not(test.obj_dir + '/' + test.vm_prefix + '__Syms.h', r'#include "\S*__03A__03A')

test.passes()
