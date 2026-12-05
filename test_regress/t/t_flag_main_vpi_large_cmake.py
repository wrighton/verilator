#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import glob
import os
import re

import vltest_bootstrap

# If a test fails, broken .cmake may disturb the next run
test.clean_objs()

test.scenarios('vlt')
test.top_filename = test.obj_dir + "/t.v"
test.pli_filename = "t/t_flag_main_vpi_dpi_lib_create.cpp"
test.golden_filename = "t/t_flag_main_vpi_dpi_lib_create.out"

if not test.have_cmake:
    test.skip("Test requires CMake; ignore error since not available or version too old")

# As t_flag_main_vpi_dpi_lib_create without the library, of many modules, each in its own files
MODULES = 200
with open(test.top_filename, 'w', encoding="utf8") as fh:
    fh.write("module plib (input clk);\n"
             "  export \"DPI-C\" function px;\n"
             "  function int px();\n"
             "    return 7;\n"
             "  endfunction\n"
             "endmodule\n")
    for i in range(MODULES):
        fh.write("module m%d (input clk, output int q);\n"
                 "  /*verilator no_inline_module*/\n"
                 "  always @(posedge clk) q <= q + %d;\n"
                 "endmodule\n" % (i, i + 1))
    fh.write("module t;\n"
             "  reg clk = 0;\n"
             "  always #5 clk = ~clk;\n"
             "  plib p (.clk(clk));\n")
    for i in range(MODULES):
        fh.write("  int q%d;\n  m%d u%d (.clk(clk), .q(q%d));\n" % (i, i, i, i))
    fh.write("  initial #100 $finish;\n"
             "endmodule\n")

test.run(logfile=test.obj_dir + "/cmake.log",
         cmd=[
             'cd "' + test.obj_dir + '" && cmake ' + test.t_dir + '/' + test.name,
             "-DCMAKE_PREFIX_PATH=" + os.environ["VERILATOR_ROOT"],
             "-DTEST_TOP=" + os.path.abspath(test.top_filename)
         ])
test.run(logfile=test.obj_dir + "/build.log",
         cmd=['cd "' + test.obj_dir + '" && cmake --build . -j ' + str(test.max_procs)])

test.run(logfile=test.obj_dir + "/pli_compile.log",
         cmd=[os.environ['CXX'], *test.pli_flags, "-DIS_VPI", test.pli_filename])

test.execute(executable=test.obj_dir + "/Vt",
             all_run_flags=["+verilator+vpi+" + test.obj_dir + "/libvpi.so"],
             check_finished=True,
             expect_filename=test.golden_filename)

exported = test.run_capture("nm -D --defined-only " + test.obj_dir + "/Vt")
if not re.search(r' px$', exported, re.M):
    test.error("Not exported: px")
# With a linker that takes a list of the symbols to export, the objects were listed to the step
# adding their symbols to it, more than one command argument may hold
args = glob.glob(test.obj_dir + "/**/Vt__dynamic_exe*.cmake", recursive=True)
if not args:
    test.skip("Linker takes no dynamic list")
objects = re.search(r'set\(OBJECTS \[==\[(.*?)\]==\]\)', test.file_contents(args[0]), re.S)
if not objects or len(objects.group(1)) <= 128 * 1024:
    test.error("Objects listed fit in a command argument")

test.passes()
