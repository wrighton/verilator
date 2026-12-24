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

test.compile(verilator_flags2=["--binary", "--stats", "-Wno-UNOPTTHREADS"])

if test.vlt_all:
    test.file_grep(test.stats, r"Scheduling, 'act' pre triggers of several items\s+(\d+)", 200)

# The trigger vector has no triggers for these, which would make it six words longer
if test.vlt_all:
    test.file_grep(test.obj_dir + "/" + test.vm_prefix + "___024root.h",
                   r"VlUnpacked<::QData/\*63:0\*/, (\d+)> __VactTriggered;",
                   9 if test.vltmt else 10)

test.execute()

test.passes()
