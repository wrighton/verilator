#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import os

import vltest_bootstrap

test.scenarios('vltmt')

# Without -fhier-reuse this is no error
test.compile(verilator_flags2=['--binary', '--hierarchical'], threads=4)

for mod in ('wide', 'narrow'):
    test.run(logfile=test.obj_dir + "/" + mod + ".log",
             cmd=[
                 os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--cc", "-fhier-reuse",
                 "--lib-create", mod, "--prefix", "V" + mod, "--top-module", mod, "-Mdir",
                 test.obj_dir + "/" + mod, "-DTEST_LIB", test.top_filename
             ])

# A write through a virtual interface has no order with the reads of the variable
test.compile(verilator_flags2=['--binary', '-fhier-reuse', '-DTEST_TOP'] +
             [test.obj_dir + "/" + mod + "/" + mod + ".sv" for mod in ('wide', 'narrow')],
             threads=4,
             fails=True,
             expect_filename=test.golden_filename)

test.passes()
