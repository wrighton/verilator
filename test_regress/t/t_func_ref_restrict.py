#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import re

import vltest_bootstrap

test.scenarios('simulator')

# Optimized, as the C++ compiler reorders the reads only then
test.compile(verilator_flags2=[
    '--binary', '-MAKEFLAGS OPT_FAST=-O2', '-MAKEFLAGS OPT_SLOW=-O2', '-MAKEFLAGS OPT_GLOBAL=-O2'
])

# A function whose arguments passed by reference may refer to no variable it, or a function it
# calls, accesses keeps the model __restrict, and the others do not
headers = ''
for filename in test.glob_some(test.obj_dir + '/*.h'):
    with open(filename, 'r', encoding='utf8') as fh:
        headers += fh.read()
RESTRICTED = ('noAlias', 'virtOther')
UNRESTRICTED = ('pkgVar', 'moduleElem', 'instTask', 'viaCallee', 'viaCallee2', 'fwdTarget',
                'viaQueue', 'virt', 'virtVia', 'virtStr', 'virtReal', 'viaVirtual', 'g_TOP__t__ia',
                'g_TOP__t__ib')
for name in RESTRICTED + UNRESTRICTED:
    restricted = re.search(r'_' + name + r'\(\w+__Syms\* __restrict vlSymsp', headers)
    if (name in RESTRICTED) != bool(restricted):
        test.error(name + (' lost' if name in RESTRICTED else ' kept') +
                   ' __restrict on the model')

test.execute()

test.passes()
