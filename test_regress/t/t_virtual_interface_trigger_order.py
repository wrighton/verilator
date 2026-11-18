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

test.scenarios('vlt_all')

# Verilating the same design with other heap layouts gives the same code, without the debug
# flags a run of the tests may add
builds = (('a', ''), ('b', 'GLIBC_TUNABLES=glibc.malloc.mxfast=0'),
          ('c', 'GLIBC_TUNABLES=glibc.malloc.tcache_count=0'))
for name, env in builds:
    test.run(cmd=[
        "VERILATOR_TEST_FLAGS=", env, os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--cc",
        "--timing", "--Mdir", test.obj_dir + "/" + name, test.top_filename
    ],
             logfile=test.obj_dir + "/" + name + ".log",
             verilator_run=True)
for filename in test.glob_some(test.obj_dir + "/a/*.cpp") + test.glob_some(test.obj_dir +
                                                                           "/a/*.h"):
    for name, _ in builds[1:]:
        test.files_identical(filename, filename.replace("/a/", "/" + name + "/"))

test.compile(verilator_flags2=['--binary'])

test.execute()

test.passes()
