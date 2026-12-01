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
test.top_filename = "t/t_property_not_wait_attempts.v"

test.compile(verilator_flags2=['--binary', '--assert', '--coverage-user', '-DVACUOUS_OFF'])

test.execute(all_run_flags=["+verilator+coverage+file+" + test.obj_dir + "/coverage.dat"])

# $assertvacuousoff changes no coverage
for cover, count in (('g_goto2', 0), ('g_goto1', 0), ('g_goto12', 0), ('g_rep', 188),
                     ('g_cat', 67), ('g_impl', 0), ('g_seqg', 67), ('u_nc', 114), ('u_nc0', 16),
                     ('u_gr', 31), ('u_or1', 67), ('u_or2', 36), ('g_nc1', 0), ('g_ncr', 67),
                     ('g_un2', 67), ('g_rep2', 157), ('u_or5', 0)):
    for name in (cover, cover + '_q'):
        test.file_grep(test.coverage_filename,
                       r"\x01o\x02" + name + r"\x01.*' " + str(count) + "$")

test.passes()
