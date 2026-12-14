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
test.top_filename = "t/t_queue_bounded_copy.v"

test.compile(verilator_flags2=['--binary', '--stats'])

test.file_grep(test.stats, r'Optimizations, Gate signals inlined\s+(\d+)', 29)
# A bound above the largest unsigned int keeps its size in the type of the model
test.file_grep_any(test.glob_some(test.obj_dir + "/*.h"),
                   r'VlQueue<::IData/\*31:0\*/, 4294967297>')
# One not fitting an int64_t is unsigned
test.file_grep_any(test.glob_some(test.obj_dir + "/*.h"),
                   r'VlQueue<::IData/\*31:0\*/, 9223372036854775809ULL>')

test.execute()

test.passes()
