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

test.compile(verilator_flags2=['--binary', '--stats'], threads=2 if test.vltmt else 1)

test.execute()

# The 'iff' triggers on the events only their blocking fires trigger: 'f', 'k', 'l', 'n', 'p',
# 'pg_e', 'two_a' and 'two_b'
test.file_grep(test.stats, r"Scheduling, event 'iff' triggers latched at every fire\s+(\d+)", 8)

test.passes()
