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

test.compile(make_main=False,
             verilator_flags2=[
                 '--exe', '--timing', '-fno-dead-methods', '--output-split-cfuncs', '100',
                 '--stats', test.pli_filename
             ])

# The parts are outlined, and only those using the process get it
test.file_grep(test.stats, r'Outline, functions created\s+(\d+)', 11)
test.file_grep(test.stats, r'Outline, functions created given a process\s+(\d+)', 5)

# Only the coroutines that call a function needing a process make their own
own = 0
for filename in test.glob_some(test.obj_dir + "/*.cpp"):
    own += test.file_contents(filename).count(
        "VlProcessRef vlProcess = std::make_shared<VlProcess>();")
if own != 2:
    test.error("Expected 2 functions making their own process, got " + str(own))

test.execute()

test.passes()
