#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt')  # UNOPTTHREADS in vltmt, as only small processes run in parallel

test.compile(verilator_flags2=['--binary', '--stats'])

test.execute()

# A target in each instance, all keeping their values in one variable of the module
test.file_grep(test.stats, r'Timing, delayed NBA targets skipping unchanged updates\s+(\d+)', 100)
test.file_grep(test.stats, r'Timing, delayed NBA target value variables\s+(\d+)', 1)

test.passes()
