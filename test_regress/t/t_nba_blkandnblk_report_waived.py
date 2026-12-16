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
test.top_filename = "t/t_nba_blkandnblk_report.v"

# Waivers matching the exact reports of before still apply
test.lint(verilator_flags2=['-Wno-MULTIDRIVEN', '--stats', 't/t_nba_blkandnblk_report_waived.vlt'])

# No procedure is kept from being combinational, for the same reports as before
test.file_grep(test.stats, r'Active, always not combinational, writes NBA target\s+(\d+)', 0)

test.passes()
