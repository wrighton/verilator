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

# The reasons a port stays separate are described in the debug output only
test.compile(verilator_flags2=[
    '--binary', '--stats', test.pli_filename, '--debug', '--debugi', '0', '--dumpi-tree', '0',
    '--debugi-V3Tristate', '4'
])

test.file_grep(
    test.compile_log_filename,
    r"Force value 'd' keeps 'why_dpi_child\.p' separate: operand in 'why_dpi_src_if' at .*: clocking"
    r" block in 'why_dpi_src_if' at"
    r" .*: 'clk' <- 'clk' <- 'en', written by untraced code in 'why_dpi_if' at .*, reached from"
    r" DPI exports <- TASK 'why_dpi_tick' at .* <- ALWAYS at ")
test.file_grep(
    test.compile_log_filename,
    r"Force value 'd' keeps 'why_install_child\.p' separate: operand in 'why_install_src_if' at .*:"
    r" clocking block in"
    r" 'why_install_src_if' at .*: 'clk' <- 'clk', written by code calling a task or a function"
    r" with side effects in 'why_install_top' at ")
test.file_grep(test.stats,
               r'Tristate, Forced input ports kept separate for their force values\s+(\d+)', 2)

test.execute()

test.passes()
