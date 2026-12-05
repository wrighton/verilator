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

# Only GCC devirtualizes speculatively, so only there may the user's -CFLAGS, which come after the
# flag, undo it
clang = '__clang__' in test.run_capture(cxx + " -dM -E -x c++ /dev/null 2>&1", check=False)
optout = '' if clang else ' .*-fdevirtualize-speculatively'

# The files of a small model, compiled as one
test.clean_objs()
test.compile(verilator_flags2=['--binary'] +
             ([] if clang else ['-CFLAGS -fdevirtualize-speculatively']))

test.file_grep(test.compile_log_filename,
               '-fno-devirtualize-speculatively' + optout + r' .*-c -o \S*__ALL\.o \S*__ALL\.cpp')

test.passes()
