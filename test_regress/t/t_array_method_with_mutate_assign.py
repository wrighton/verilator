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

# The values read are checked; where AddressSanitizer is available, also that no read is past an
# array's elements or of an element removed. Without --debug-check, whose check rejects an
# assignment in a 'with' clause until such an assignment is marked as a write
flags = ['--no-debug-check']
if test.have_dev_asan and not test.tsan:
    flags += ['-CFLAGS -fsanitize=address -LDFLAGS -fsanitize=address']

test.compile(verilator_flags2=flags)

test.execute()

test.passes()
