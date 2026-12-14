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
test.top_filename = "t/t_class_split_include.v"

# As t_class_split_include, with tracing
test.compile(verilator_flags2=[
    '--binary', '--trace-vcd', '+define+TRACE', '--output-split 1', '--output-split-cfuncs 1',
    '-CFLAGS -Werror=delete-incomplete'
])

test.execute()

# A class package's static member is traced with its value
vcd = test.file_contents(test.obj_dir + '/simx.vcd')
m = re.search(r'\$var \S+ \d+ (\S+) g (?:\[31:0\] )?\$end', vcd)
if not m or not re.search(r'\nb0*111111 ' + re.escape(m.group(1)) + r'\n', vcd):
    test.error("No value 'h3f traced for the class static g")

test.passes()
