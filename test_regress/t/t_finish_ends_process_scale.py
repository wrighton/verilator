#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt')
test.top_filename = test.obj_dir + "/t_finish_ends_process_scale.v"

# The statements of a process with many $finish are walked once each
N = 20000
with open(test.top_filename, 'w', encoding="utf8") as fh:
    fh.write("module t;\n  int x;\n  initial begin\n")
    for k in range(N):
        fh.write("    if (x == %d) $finish;\n" % k)
    fh.write("  end\nendmodule\n")

test.lint(verilator_flags2=['--stats'])

steps = test.file_grep(test.stats, r'LinkJump, \$finish process statements\s+(\d+)')
if steps and int(steps[0]) > 4 * N:
    test.error("Statements walked not linear: " + steps[0])

test.passes()
