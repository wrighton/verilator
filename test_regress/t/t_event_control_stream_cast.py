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

# The iff guards' conversions check their sizes at run time, so are not pure
test.compile(verilator_flags2=['--binary', '-Wno-SIDEEFFECT'])

test.execute()

# The descriptions of the expressions waited for, made by Verilator, of the conversions as they
# order and slice the queue's bits, and of the patterns with their keys
if test.vlt_all:
    cpps = test.glob_some(test.obj_dir + "/" + test.vm_prefix + "*.cpp")
    test.file_grep_any(cpps, r"@\( logic \[63:0\] '\(int\[\$\]'\(\$_CVTARRAY\(t\.q\)\)\)\)")
    test.file_grep_any(
        cpps, r"@\( logic \[63:0\] '\(int\[\$\]'\(\$_CVTARRAY\(t\.q, reverse, block 8\)\)\)\)")
    test.file_grep_any(cpps, r"'\{64'h1: 32'sh5, default: 32'sh3\}")

test.passes()
