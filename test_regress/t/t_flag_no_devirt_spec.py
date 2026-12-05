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
test.top_filename = "t/t_a1_first_cc.v"

# Whether the compiler takes the flag, by the rule of configure's check
mkf = test.file_contents(os.environ['VERILATOR_ROOT'] + "/include/verilated.mk")
cxx = re.search(r'^CXX = (.*)$', mkf, re.MULTILINE).group(1)
if test.run_capture(cxx +
                    " -fno-devirtualize-speculatively -Werror -fsyntax-only -x c++ /dev/null 2>&1",
                    check=False):
    test.skip("Compiler without -fno-devirtualize-speculatively")

# Files split, so built in parallel with their precompiled header
test.compile(verilator_flags2=['--binary', '--output-split 1'])

test.file_grep(test.compile_log_filename,
               r'-fno-devirtualize-speculatively .*-x c\+\+-header .*__pch\.h ')
test.file_grep(test.compile_log_filename,
               r'-fno-devirtualize-speculatively .*-include \S*__pch\.h\.fast -c ')

test.passes()
