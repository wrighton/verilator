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
test.top_filename = "t/t_property_abort_nested_attempts.v"

test.compile(verilator_flags2=['--binary', '--assert', '--coverage-user', '-DVACUOUS_OFF'])

test.execute(all_run_flags=["+verilator+coverage+file+" + test.obj_dir + "/coverage.dat"])

# $assertvacuousoff changes no coverage
for cover, count in (('n_acc', 19), ('n_rej', 4), ('n_outer', 0), ('n_sync', 29), ('n_rej2', 13),
                     ('n_chain', 22), ('n_same', 3), ('n_last', 11), ('n_both', 4),
                     ('n_noncons', 0), ('x_accrej', 53), ('x_rejacc', 53), ('x_accacc', 53)):
    for name in (cover, cover + '_q'):
        test.file_grep(test.coverage_filename,
                       r"\x01o\x02" + name + r"\x01.*' " + str(count) + "$")

test.passes()
