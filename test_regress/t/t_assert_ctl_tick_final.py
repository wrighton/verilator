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

test.compile(verilator_flags2=['--binary', '--assert', '--no-stop-fail'])

test.execute()

for tag, count in (('TASK', 2), ('FUNCTION', 2), ('EVENT_TRIGGER', 2), ('VIRTUAL_PLAIN', 2),
                   ('STRONG_TASK', 1), ('VIRTUAL_BAD', 0), ('VIRTUAL_WAIT_BAD', 0),
                   ('DISABLE_FORK_BAD', 0), ('FORK_BAD', 0)):
    test.file_grep_count(test.run_log_filename, r'^' + tag + r'$', count)
# The default error, of the six actions it replaces
test.file_grep_count(test.run_log_filename, r'Assertion failed in t$', 12)

test.passes()
