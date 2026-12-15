#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt_all')

if not test.have_coroutines:
    test.skip("No coroutine support")

test.compile(v_flags2=["--binary", "t/" + test.name + ".cpp", "--stats"],
             threads=(2 if test.vltmt else 1))

test.file_grep(test.stats, r'Optimizations, Hierarchical DPI wrappers with costs\s+(\d+)', 1)

init_emitc = int(test.file_grep(test.stats, r"Size of eval, instr - 'initial', emitc\s+(\d+)")[0])
if init_emitc < 80000:
    test.error(f"Unexpected initial emitc instr count: {init_emitc}")

test.execute()

test.passes()
