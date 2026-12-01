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

test.compile(verilator_flags2=['--binary', '--assert', '--coverage-user'])

test.execute(all_run_flags=["+verilator+coverage+file+" + test.obj_dir + "/coverage.dat"])

# The coverage counts each match, with a pass statement or not
for cover, count in (('s_plus', 466), ('s_cat', 413), ('s_min2', 904), ('s_tail', 916),
                     ('s_or', 471), ('s_orgoto', 834), ('s_goto', 1132), ('s_isect', 98)):
    for name in (cover, cover + '_q'):
        test.file_grep(test.coverage_filename,
                       r"\x01o\x02" + name + r"\x01.*' " + str(count) + "$")

test.passes()
