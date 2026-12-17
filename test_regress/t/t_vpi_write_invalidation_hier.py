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
test.top_filename = "t/t_vpi_write_invalidation.v"
test.pli_filename = "t/t_vpi_write_invalidation.cpp"
test.golden_filename = "t/t_vpi_write_invalidation_hier.out"

# The same with the sibling instances as hierarchical blocks, with writes through the VPI
# only into the top level model
test.compile(make_top_shell=False,
             make_main=False,
             verilator_flags2=[
                 "--exe", "--vpi", "--hierarchical", "-fvpi-write-invalidation",
                 "+define+TEST_HIER", test.pli_filename, "-CFLAGS -DTEST_INVAL=1",
                 "-CFLAGS -DTEST_TOP_ONLY"
             ],
             threads=(2 if test.vltmt else 1))

test.execute(expect_filename=test.golden_filename)

test.passes()
