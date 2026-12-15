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

# With the trigger debug dump compiled, whose descriptions quote the patterns' string keys
test.compile(verilator_flags2=["--binary", "--timing", "-CFLAGS", "-DVL_DEBUG"])

test.execute()

# The descriptions of the expressions waited for, made by Verilator, of the patterns
if test.vlt_all:
    cpps = test.glob_some(test.obj_dir + "/" + test.vm_prefix + "*.cpp")
    test.file_grep_any(cpps, r"@\( \(t\.d == byte\[\]'\{8'hd0, 8'h35\}\)\)")
    test.file_grep_any(cpps, r"@\( \(t\.d == byte\[\]'\{64'h1: 8'h35, default: 8'hd0\}\)\)")
    test.file_grep_any(cpps, r"d_id__x_\d+ = \{8'hd0, t\.d2\};")
    test.file_grep_any(cpps,
                       r"@\( \(t\.a == int\[string\]'\{\\\"k\\\": 32'sh5, default: 32'sh1\}\)\)")
    test.file_grep_any(cpps, r"@\( \(t\.wa == int\[\*\]'\{")
    test.file_grep_any(cpps,
                       r"@\( \(t\.s == struct \{ int x; int y; \}'\{x: 32'sh1, y: 32'sh2\}\)\)")
    test.file_grep_any(
        cpps,
        r"@\( \(t\.es == struct \{ int \\\\has\.dot ; int \\\\default ; \}'\{\\\\has\.dot : 32'sh1, \\\\default : 32'sh2\}\)\)"
    )
    test.file_grep_any(cpps, r"t\.ak == int\[int\[0:1\]\]'\{'\{0:32'sh1, 1:32'sh2\}: 32'sh7\}")
    test.file_grep_any(cpps, r"@\( \(t\.de == byte\[\]'\{\}\)\)")
    test.file_grep_any(cpps, r"t\.c == \$unit::C\[\]'\{null\}")
    test.file_grep_any(cpps, r"t\.fd == int\[\]\[\]'\{t\.f\}")

test.passes()
