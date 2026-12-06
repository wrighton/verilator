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

MSG = r"%Error-UNSUPPORTED: t/t_event_control_cond_4state_unsup.v:{}:\d+: {}"
COND = "Unsupported: event control on a conditional of events with a condition with X or Z bits"
NESTED = "Unsupported: don't know how to deal with tristate logic in the conditional expression"

for define, line, msg in (('LITERAL_Z', 15, COND), ('LITERAL_X', 17, COND),
                          ('PARAMETER', 19, COND), ('FOLDED', 21, COND), ('NESTED', 23, NESTED)):
    test.lint(fails=True, v_flags2=['--timing', '-D' + define])
    test.file_cache_clear()  # The log of each run has the same name
    test.file_grep(test.compile_log_filename, MSG.format(line, msg))

test.passes()
