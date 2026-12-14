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

test.execute()

if test.vlt_all:
    # A copy dropping elements warns, as many times as it is made
    test.file_grep(
        test.run_log_filename,
        r'%Warning: Bounded queue \[\$:1\] overflow, attempted size 3 exceeds maximum size 2')

test.passes()
