#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt')

# Only the Verilation of the inner block itself finds the event control needs --timing
BAD = "initial forever begin @(posedge clk); ++count; end"
GOOD = "always @(posedge clk) ++count;"


def write_design(filename, process):
    test.write_wholefile(
        filename, """
module t (input logic clk, output int o);
  outer u_outer (.*);
endmodule
module outer (input logic clk, output int o);
  /*verilator hier_block*/
  inner u_inner (.*);
endmodule
module inner (input logic clk, output int o);
  /*verilator hier_block*/
  int count = 0;
  """ + process + """
  assign o = count;
endmodule
""")


def verilate(name, flags, fails=False):
    test.run(cmd=[
        os.environ["VERILATOR_ROOT"] + "/bin/verilator", flags, "--hierarchical", "--prefix", "Vt",
        "--top-module t", "--Mdir", test.obj_dir + "/" + name, test.obj_dir + "/" + name + ".v"
    ],
             logfile=test.obj_dir + "/" + name + ".log",
             fails='any' if fails else False,
             verilator_run=True)


for run_name, run_flags in (("cc", "--cc"), ("build", "--cc --build")):
    base = test.obj_dir + "/" + run_name
    write_design(base + ".v", BAD)
    # Must not be skipped the second time, as if the first had succeeded
    for _ in range(2):
        verilate(run_name, run_flags, fails=True)
        test.file_grep(base + ".log", r'%Error-NEEDTIMINGOPT: ')

    write_design(base + ".v", GOOD)
    verilate(run_name, run_flags)
    if not os.path.exists(base + "/Vt.h"):
        test.error("No model made")

    # This one is skipped
    before = os.stat(base + "/Vt_hier.mk").st_mtime_ns
    verilate(run_name, run_flags)
    if os.stat(base + "/Vt_hier.mk").st_mtime_ns != before:
        test.error("Identical Verilation not skipped")

test.passes()
