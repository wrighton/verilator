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
test.top_filename = "t/t_inout_top_outside.v"
test.pli_filename = "t/t_inout_top_outside.cpp"

# The same design as a library, whose wrapper is the top
lib_dir = test.obj_dir + "/outside"
test.mkdir_ok(lib_dir)

test.run(logfile=lib_dir + "/vlt_compile.log",
         cmd=[
             "perl", os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--cc", "--build",
             "--no-timing", "-Wno-UNOPTFLAT", "--prefix", "Vt_outside", "-Mdir", lib_dir,
             "--lib-create", "outside", "--top-module", "t", test.top_filename
         ],
         verilator_run=True)

test.top_filename = lib_dir + "/outside.sv"

test.compile(make_top_shell=False,
             make_main=False,
             verilator_flags2=[
                 '--exe', '--no-timing', '-Wno-UNOPTFLAT', '-LDFLAGS', 'outside/liboutside.a',
                 test.pli_filename
             ])

test.execute()

test.passes()
