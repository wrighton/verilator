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

test.lint(verilator_flags2=['--assert --stats'])

test.file_grep(test.stats, r'Assertions, NFA boolean sequence operators lowered\s+(\d+)', 1024)
test.file_grep(test.stats, r'Assertions, NFA boolean sequence operator lowering visits\s+(\d+)',
               4108)

test.passes()
