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
test.top_filename = "t/t_property_abort_always_ctl.v"

test.compile(verilator_flags2=['--binary', '--assert', '--stats', '+define+T_VACUOUS_OFF', '+define+T_ACTION_OTHER'])

test.execute()

# Lowered by the automaton merging its attempts
test.file_grep(test.stats, r'Assertions, NFA aborts of implications merged for action controls\s+(\d+)', 1)

test.passes()
