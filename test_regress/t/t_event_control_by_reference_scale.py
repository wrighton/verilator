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
test.top_filename = test.obj_dir + "/t_event_control_by_reference_scale.v"

# A task waiting on events of array elements selected by each of many arguments: the task is
# scanned for writes once, not once for each argument
ARGS = 200

with open(test.top_filename, "w", encoding="utf8") as fh:
    fh.write("interface bus_if (input logic clk);\n")
    fh.write("  clocking cb @(posedge clk);\n  endclocking\nendinterface\n")
    fh.write("class Waiter;\n  virtual bus_if m_vifs[2];\n")
    fh.write("  task run(" + ", ".join(f"int k{i}" for i in range(ARGS)) + ");\n")
    for i in range(ARGS):
        fh.write(f"    @(m_vifs[k{i}].cb);\n")
    fh.write("  endtask\nendclass\n")
    fh.write("module t;\n  logic clk = 1'b0;\n  bus_if b (clk);\n  initial begin\n")
    fh.write("    automatic Waiter w = new;\n    w.m_vifs[0] = b;\n    w.m_vifs[1] = b;\n")
    fh.write("    w.run(" + ", ".join(str(i % 2) for i in range(ARGS)) + ");\n")
    fh.write("  end\nendmodule\n")

test.compile(verilator_flags2=["--binary", "--stats"], verilator_make_gmake=False)

test.file_grep(test.stats,
               r'Timing, event controls on events of array elements read in place\s+(\d+)', ARGS)
test.file_grep(test.stats, r'Timing, functions scanned for writes of event selectors\s+(\d+)', 1)

test.passes()
