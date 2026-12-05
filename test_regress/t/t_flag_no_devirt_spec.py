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

# Files split, so built in parallel with their precompiled headers
test.clean_objs()
test.compile(verilator_flags2=['--binary', '--output-split 1', test.pli_filename] +
             ([] if clang else ['-CFLAGS -fdevirtualize-speculatively']))

flag = '-fno-devirtualize-speculatively' + optout
for kind in ('fast', 'slow'):
    test.file_grep(test.compile_log_filename,
                   flag + r' .*-x c\+\+-header \S*__pch\.h -o \S*__pch\.h\.' + kind + r'\.gch')
    # GCC includes the precompiled header by its name, Clang by the name of the file it is in
    test.file_grep(test.compile_log_filename,
                   flag + r' .*-include(-pch)? \S*__pch\.h\.' + kind + r'\S* -c ')
test.file_grep(test.compile_log_filename, flag + r' .*-c -o verilated\.o \S*verilated\.cpp')
# The user's C++ file is not
test.file_grep(test.compile_log_filename,
               r'-c -o t_flag_no_devirt_spec\.o \S*t_flag_no_devirt_spec\.cpp')
test.file_grep_not(test.compile_log_filename,
                   r'-fno-devirtualize-speculatively .*-c -o t_flag_no_devirt_spec\.o ')

test.passes()
