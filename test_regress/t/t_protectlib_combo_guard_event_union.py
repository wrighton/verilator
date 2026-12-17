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
test.top_filename = "t/t_protectlib_combo_guard_event_union.v"

test.timeout(60)

test.compile(verilator_flags2=[
    '--lib-create', 'sub', '--top-module', 'sub', '--timing', '--stats', '-Wno-UNOPTPUBLIC'
],
             verilator_make_gmake=False)

# The public function keeps the guard off, after the search for events in its argument
test.file_grep_not(test.stats, r'Scheduling, library combo eval guard enabled')

test.passes()
