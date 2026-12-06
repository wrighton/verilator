#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('simulator')
# An event assigned another event may stop being the event waited on, so the waits on it
# evaluate their triggers always
test.top_filename = "t/t_event_class_handle.v"

test.compile(verilator_flags2=["--binary", "--stats", "-DASSIGN", "-CFLAGS", "-DVL_DEBUG"])

test.execute()

if test.vlt_all:
    test.file_grep(test.stats, r'Timing, event controls on class events through handles\s+(\d+)',
                   6)
    test.file_grep(
        test.stats,
        r'Timing, event controls on class events through handles evaluated always\s+(\d+)', 10)

    # A wait on a clocking block event and a class event counts as both
    test.file_grep(test.stats,
                   r'Timing, event controls on clocking block events evaluated always\s+(\d+)', 2)

test.passes()
