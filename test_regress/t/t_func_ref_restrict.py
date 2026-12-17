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

# Optimized, as the C++ compiler reorders the reads only then
test.compile(verilator_flags2=[
    '--binary', '-MAKEFLAGS OPT_FAST=-O2', '-MAKEFLAGS OPT_SLOW=-O2',
    '-MAKEFLAGS OPT_GLOBAL=-O2'
])

# A function whose calls bind its arguments passed by reference to no variable it accesses
# keeps the model __restrict, and the others do not
header = test.glob_one(test.obj_dir + '/' + test.vm_prefix +
                       '_t__03A__03AC__Vclpkg.h')
test.file_grep(header, r'noAlias\(\w+__Syms\* __restrict vlSymsp')
test.file_grep(header, r'pkgVar\(\w+__Syms\* vlSymsp')

test.execute()

test.passes()
