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
test.top_filename = "t/t_protectlib_combo_guard_timing_vpi.v"
test.pli_filename = "t/t_protectlib_combo_guard_timing_vpi.cpp"

test.compile(make_main=False,
             verilator_flags2=[
                 '--exe', '--vpi', '--timing', '-fhier-reuse', '--hierarchical', '--stats',
                 test.pli_filename
             ])

# The model using the library reuses the combinational results instead of a guard
test.file_grep_not(test.obj_dir + "/Vsub/Vsub__stats.txt", r'results not reused')

test.execute()

test.passes()
