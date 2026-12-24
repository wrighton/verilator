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
             verilator_flags2=[
                 '--exe', test.pli_filename, '--threads-dpi all',
                 '-CFLAGS -DVL_THREADS_SERIAL_COST=0'
             ],
             threads=2)

test.execute(fails=True)
test.file_grep_count(test.run_log_filename, r'Verilog \$stop', 1)
test.file_grep_not(test.run_log_filename, r'did not end')

test.passes()
