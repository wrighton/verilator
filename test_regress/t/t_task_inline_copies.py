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

test.compile(verilator_flags2=['--binary', '--timing', '--stats'])

test.execute()

if test.vlt_all:
    # The first task of the chain, too large once the calls in it are inlined
    test.file_grep(test.stats,
                   r'Optimizations, Functions not inlined as too large to copy\s+(\d+)', 1)

test.passes()
