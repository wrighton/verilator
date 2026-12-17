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

# The library is created without --vpi, the model using it has --vpi
lib_dir = test.obj_dir + "/libchild"
test.mkdir_ok(lib_dir)

test.run(logfile=lib_dir + "/vlt_compile.log",
         cmd=[
             "perl", os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--cc", "--lib-create",
             "libchild", "--prefix", "Vlibchild", "-Mdir", lib_dir, "t/" + test.name + ".v"
         ],
         verilator_run=True)

test.run(logfile=lib_dir + "/gcc.log",
         cmd=[os.environ["MAKE"], "-C", lib_dir, "-f", "Vlibchild.mk"])

test.file_grep(lib_dir + "/libchild.sv", r'^verilator_lib -module "libchild" -effects 32\'d17$')

test.compile(verilator_flags2=[
    "--binary", "--vpi", "--stats", "+define+PROCESS_TOP", lib_dir + "/libchild.sv", "-LDFLAGS",
    "libchild/liblibchild.a", "t/t_timing_zerodelay_partition_hier_vpi_late.cpp"
],
             threads=(2 if test.vltmt else 1))

test.file_grep(test.stats, r'Scheduling, zero delay, logic pinned, VPI-public access\s+(\d+)', 1)

test.execute()

test.passes()
