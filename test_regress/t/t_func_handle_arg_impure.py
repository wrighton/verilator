#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import re

import vltest_bootstrap

test.scenarios('simulator')

# The event control's condition calls a function, which is evaluated through a copy and so
# warned about as a possible side effect; the test checks it still builds and runs as before
test.compile(verilator_flags2=['--binary', '-Wno-SIDEEFFECT'])

if test.vlt_all:
    root_files = test.glob_some(test.obj_dir + "/" + test.vm_prefix + "___024root*.cpp")

    def calls(method):
        # A comment may follow the name, e.g. with --runtime-debug
        pattern = re.compile(r'__VnoInFunc_' + method + r'(?:/\*.*?\*/)?\(')
        return sum(len(pattern.findall(test.file_contents(filename))) for filename in root_files)

    # The call of the method writing through a handle is kept, that of the pure one folded away
    for method, expected in (('wr', 1), ('rd', 0)):
        if calls(method) != expected:
            test.error("Calls of " + method + ": got " + str(calls(method)) + " expected " +
                       str(expected))

test.execute()

test.passes()
