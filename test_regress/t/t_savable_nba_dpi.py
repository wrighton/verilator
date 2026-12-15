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

test.compile(make_main=False, verilator_flags2=['--savable', '--exe', test.pli_filename])

test.execute()

# A warning for each save with updates pending, none for the one with none; the golden names the
# files below OBJ_DIR
with open(test.golden_filename, 'r', encoding="utf8") as fh:
    expected = fh.read().replace('OBJ_DIR', test.obj_dir)
expected_filename = test.obj_dir + '/expected.out'
with open(expected_filename, 'w', encoding="utf8") as fh:
    fh.write(expected)
test.files_identical(test.run_log_filename, expected_filename, is_logfile=True)

test.passes()
