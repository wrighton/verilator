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

# The descriptions of the expressions waited for, made by Verilator, of the patterns and of the
# conversions of a packed value to a queue
if test.vlt_all:
    cpps = test.glob_some(test.obj_dir + "/" + test.vm_prefix + "*.cpp")
    test.file_grep_any(cpps, r"@\( \(t\.q == '\{32'sh3, 32'sh2\}\)\)")
    test.file_grep_any(
        cpps,
        r"@\( \(int\[\$\]'\(\$_CVTARRAY\(int\[\$\]'\(\$_CVTARRAY\(t\.w\)\)\)\) == '\{32'sh3, 32'sh5\}\)\)"
    )

test.passes()
