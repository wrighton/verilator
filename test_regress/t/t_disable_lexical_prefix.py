#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

# The instance prefix V3LinkDot keeps of each disable by path through an instance, as the process
# queue of the block or task V3LinkJump refers to through it. Any prefix naming the same instance
# runs alike, so this is not observable in behaviour, and the tree dump is checked, by a regular
# expression, not as a golden (test_regress/AGENTS.md)

import vltest_bootstrap

test.scenarios('vlt')
test.top_filename = "t/t_disable_lexical_inst.v"

test.lint(verilator_flags2=["--timing", "--dump-tree"])

tree = test.glob_one(test.obj_dir + "/*_linkjump.tree")
QUEUES = (("inner", "u1"), ("outer", "u2"), ("inner", "u4"), ("tk", "u3"), ("b", "u2"))
for queue, prefix in QUEUES:
    test.file_grep(
        tree,
        r"VARXREF .* __VprocessQueue_" + queue + r"__\d+ \[LRV\] <=> \.=" + prefix + r" VAR ")

test.passes()
