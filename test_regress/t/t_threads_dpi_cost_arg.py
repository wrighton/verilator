#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vltmt')

test.compile(verilator_flags2=['--stats', test.pli_filename], threads=2)

# The two calls are most of the work, and may run at the same time
total = int(test.file_grep(test.stats, r"MTask graph, final, total graph cost\s+(\d+)")[0])
critical = int(test.file_grep(test.stats, r"MTask graph, final, critical path cost\s+(\d+)")[0])
if critical * 4 > total * 3:
    test.error(f"Calls ordered: critical path cost {critical} of {total}")

test.execute()

test.passes()
