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

test.compile(verilator_flags2=['--binary'])

test.execute()

# The descriptions of the expressions waited for, made by Verilator, of the patterns, typed by
# their queues, with their keys and default, of the concatenations splicing arrays, and of the
# conversions of a packed value to a queue
if test.vlt_all:
    cpps = test.glob_some(test.obj_dir + "/" + test.vm_prefix + "*.cpp")
    test.file_grep_any(cpps, r"@\( \(t\.q == int\[\$\]'\{32'sh3, 32'sh2\}\)\)")
    test.file_grep_any(cpps, r"@\( \(t\.q == int\[\$\]'\{64'h1: 32'sh5, default: 32'sh3\}\)\)")
    test.file_grep_any(cpps, r"@\( \(t\.bq == int\[\$:32'sh1\]'\{32'sh3\}\)\)")
    test.file_grep_any(cpps, r"@\( \(t\.m == logic \[1:0\] \[\$\]\[3:2\]'\{t\.row_other\}\)\)")
    test.file_grep_any(cpps,
                       r"@\( \(t\.m == logic \[1:0\] \[\$\]\[3:2\]'\{64'h0: t\.row_other\}\)\)")
    test.file_grep_any(cpps, r"q_id__x_\d+ = \{t\.r2, t\.a\};")
    test.file_grep_any(cpps, r"q_id__x_\d+ = \{\};")
    test.file_grep_any(
        cpps,
        r"@\( \(int\[\$\]'\(\$_CVTARRAY\(int\[\$\]'\(\$_CVTARRAY\(t\.w\)\)\)\) == int\[\$\]'\{32'sh3, 32'sh5\}\)\)"
    )

test.passes()
