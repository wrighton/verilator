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

test.compile(verilator_flags2=['--binary', '--assert'])

test.execute()

for tag, count in (('PLAIN', 2), ('BETWEEN', 1), ('FAILON_LATE', 1), ('OFF_LATE', 1),
                   ('FAILOFF_LATE', 1), ('OFF_NBA', 1), ('ON_LATE', 2), ('ON_NBA', 2),
                   ('FAILON_REACTIVE', 1)):
    test.file_grep_count(test.run_log_filename, r'^EOS_' + tag + r'$', count)

test.passes()
