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
test.top_filename = "t/t_protectlib_combo_guard_opt.v"

test.compile(make_main=False,
             verilator_make_gmake=False,
             verilator_flags2=[
                 '--lib-create', 'sub', '--top-module', 'sub', '--stats', '--timing',
                 '+define+T_DISABLE'
             ])

# Disabling the enclosing block is a jump within the combinational logic, which with
# --timing uses no delay, fork or dynamic trigger, so the guard stays enabled
test.file_grep(test.stats, r'Scheduling, library combo eval guard enabled\s+(\d+)', 1)

test.passes()
