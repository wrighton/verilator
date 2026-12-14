#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vltmt')

test.compile(make_top_shell=False,
             make_main=False,
             verilator_flags2=['--exe', '-CFLAGS', '-DVL_THREADS_SERIAL_COST=0',
                               't/' + test.name + '.cpp'],
             threads=2)

test.file_grep_any(test.glob_some(test.obj_dir + "/V" + test.name + "___024root__*.cpp"),
                   r'->addTaskFast\(')

test.execute()

test.passes()
