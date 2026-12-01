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
test.top_filename = "t/t_cover_property_negated_attempts.v"

test.compile(verilator_flags2=['--binary', '--assert', '--coverage-user', '-DVACUOUS_OFF'])

test.execute(all_run_flags=["+verilator+coverage+file+" + test.obj_dir + "/coverage.dat"])

# $assertvacuousoff changes no coverage
for cover, count in (('n_cat', 157), ('n_cat2', 158), ('n_cat3', 175), ('n_rep', 100),
                     ('n_ante', 108), ('n_bool', 67), ('n_range', 112)):
    for name in (cover, cover + '_q'):
        test.file_grep(test.coverage_filename,
                       r"\x01o\x02" + name + r"\x01.*' " + str(count) + "$")

test.passes()
