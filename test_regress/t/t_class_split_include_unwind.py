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
test.top_filename = "t/t_class_split_include.v"

# As t_class_split_include, with the model's construction failing at each allocation of a class
# package in turn; with one thread, as what is allocated by malloc is counted
test.compile(make_main=False,
             verilator_flags2=[
                 '--exe', '--timing', '--output-split 1', '--output-split-cfuncs 1',
                 test.pli_filename
             ])

test.execute()

test.passes()
