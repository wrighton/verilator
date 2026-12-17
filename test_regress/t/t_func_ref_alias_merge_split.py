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
test.top_filename = 't/t_func_ref_alias_merge.v'

# The functions split into parts, whose statements keep their order as well
test.compile(verilator_flags2=[
    '--binary', '--output-split-cfuncs 20', '-MAKEFLAGS OPT_FAST=-O2', '-MAKEFLAGS OPT_SLOW=-O2',
    '-MAKEFLAGS OPT_GLOBAL=-O2'
])

test.execute()

test.passes()
