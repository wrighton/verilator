#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import json
import vltest_bootstrap

test.scenarios('vlt')
test.top_filename = "t/t_a1_first_cc.v"

# The compile commands, which CMake writes for its Makefile and Ninja generators, from a new
# configuration
os.environ['CMAKE_EXPORT_COMPILE_COMMANDS'] = 'ON'
test.unlink_ok(test.obj_dir + "/CMakeCache.txt")
test.compile(verilator_flags2=[test.pli_filename],
             verilator_make_gmake=False,
             verilator_make_cmake=True)

cache = test.file_contents(test.obj_dir + "/CMakeCache.txt")
generator = re.search(r'^CMAKE_GENERATOR:\w+=(.*)$', cache, re.MULTILINE).group(1)
if generator not in ('Unix Makefiles', 'Ninja'):
    test.skip("No compile commands from the CMake generator " + generator)

# Whether the compiler CMake uses takes the flag, by the rule of configure's check
cxx = re.search(r'^CMAKE_CXX_COMPILER:\w+=(.*)$', cache, re.MULTILINE).group(1)
takes = not test.run_capture(
    cxx + " -fno-devirtualize-speculatively -Werror -fsyntax-only -x c++ /dev/null 2>&1",
    check=False)

# Only GCC devirtualizes speculatively, so only there may the user's -CFLAGS, which come after the
# flag, undo it
clang = '__clang__' in test.run_capture(cxx + " -dM -E -x c++ /dev/null 2>&1", check=False)
optout = '' if clang else ' .*-fdevirtualize-speculatively'
if not clang:
    test.unlink_ok(test.obj_dir + "/CMakeCache.txt")
    test.compile(verilator_flags2=[test.pli_filename, '-CFLAGS -fdevirtualize-speculatively'],
                 verilator_make_gmake=False,
                 verilator_make_cmake=True)

# The Verilated files, slow, fast and global, are compiled with it, before the user's -CFLAGS, if
# and only if it does; the user's C++ file is not
with open(test.obj_dir + "/compile_commands.json", encoding="utf8") as fh:
    commands = {os.path.basename(entry['file']): entry['command'] for entry in json.load(fh)}
user = os.path.basename(test.pli_filename)
for name in (test.vm_prefix + "__Syms__Slow.cpp", test.vm_prefix + "___024root__0.cpp",
             "verilated.cpp", user):
    command = commands.get(name)
    if command is None:
        test.error("No compile command for " + name)
    elif name != user and takes:
        if not re.search('-fno-devirtualize-speculatively' + optout, command):
            test.error("Compile command for " + name + " lacks the flag: " + command)
    elif '-fno-devirtualize-speculatively' in command:
        test.error("Compile command for " + name + " has the flag: " + command)

test.passes()
