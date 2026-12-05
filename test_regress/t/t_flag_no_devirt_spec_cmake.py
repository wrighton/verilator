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

test.compile(verilator_make_gmake=False, verilator_make_cmake=True)

# Whether the compiler CMake uses takes the flag, by the rule of configure's check
cache = test.file_contents(test.obj_dir + "/CMakeCache.txt")
cxx = re.search(r'^CMAKE_CXX_COMPILER:\w+=(.*)$', cache, re.MULTILINE).group(1)
takes = not test.run_capture(
    cxx + " -fno-devirtualize-speculatively -Werror -fsyntax-only -x c++ /dev/null 2>&1",
    check=False)

# The Verilated files are compiled with it if and only if it does
flags = test.obj_dir + "/CMakeFiles/" + test.vm_prefix + ".dir/flags.make"
regexp = r'__Syms__Slow\.cpp\.o_FLAGS = .*-fno-devirtualize-speculatively'
if takes:
    test.file_grep(flags, regexp)
else:
    test.file_grep_not(flags, regexp)

test.passes()
