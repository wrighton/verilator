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
test.pli_filename = "t/t_class_split_include.cpp"

# As t_class_split_include, with every variable public, read through the table of public
# variables, and with coverage
test.compile(verilator_flags2=[
    '--binary', '--vpi', '--public-flat-rw', '--coverage', '+define+PUBLIC_READ',
    '--output-split 1', '--output-split-cfuncs 1', '-CFLAGS -Werror=delete-incomplete',
    test.pli_filename
])

test.execute(all_run_flags=['+verilator+coverage+file+' + test.obj_dir + '/coverage.dat'])

# The covergroup of a class counts its sample
test.file_grep(test.obj_dir + '/coverage.dat', r"cg\.sampled\.auto_\d+' [1-9]")

test.passes()
