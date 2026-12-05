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

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile()

if test.vlt_all:
    # The draws are evaluated in order, so none is left among the arguments of a constraint;
    # a 128-bit draw is only in the branch taking it, and none below a constant count of up to
    # 2^32 is a call
    for filename in test.glob_some(test.obj_dir + "/" + test.vm_prefix + "*Classes*.cpp"):
        test.file_grep_not(filename, r'(?s)constraint\.\w+\([^;]*VL_RANDOM')
        test.file_grep_not(
            filename,
            r'VL_RANDOM(_RNG)?_BELOW_Q\((__Vm_rng, )?\s*(0x0{7}[0-9a-f]{9}|[0-9]{1,10})ULL\)')
    test.file_grep(test.obj_dir + "/" + test.vm_prefix + "__Classes_0__0.cpp",
                   r'\} else \{\s*__VlefCond_\d+ = VL_RANDOM(_RNG)?_BELOW_Q\(')

test.execute()

test.passes()
