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
test.top_filename = "t/t_assert_obs_defer_disable.v"

out_filename = test.obj_dir + "/V" + test.name + ".tree.json"

test.compile(verilator_flags2=['--timing', '--json-only'],
             verilator_make_gmake=False,
             make_top_shell=False,
             make_main=False)

# A block made from a statement label is marked so
test.file_grep(out_filename, r'"type":"BEGIN",[^}]*"stmtLabel":true')

test.passes()
