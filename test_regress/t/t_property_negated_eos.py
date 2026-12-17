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

# Failures at the end, in no order
for tag, count in (('IMP_1', 1), ('IMP_2', 2), ('IMP_RANGE', 1), ('NEXTTIME', 1), ('IF', 1),
                   ('PROPERTY_OR', 1), ('ACCEPT', 1), ('AND', 3), ('OR', 2), ('AND_FAILED', 1),
                   ('IMP_NOT_ALWAYS', 2), ('FAILOFF_LATE', 3)):
    test.file_grep_count(test.run_log_filename, r'^EOS_' + tag + r'$', count)
test.file_grep_count(test.run_log_filename, r'_BAD', 0)

test.passes()
