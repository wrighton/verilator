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
test.top_filename = "t/t_interface_virtual_unused2.v"

test.compile(verilator_flags2=["--debug-check", "--timing", "--dump-tree", "--dump-tree-json"])

test.execute()

# Functions with references that do not resolve are marked as not elaborated
test.file_grep_any(test.glob_some(test.obj_dir + "/*.tree"), r'\[UNELAB\]')
test.file_grep_any(test.glob_some(test.obj_dir + "/*.tree.json"), r'"unelaborated":true')

test.passes()
