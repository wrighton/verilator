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
test.top_filename = test.obj_dir + "/" + test.name + ".v"

# Waits through an element of an array of handles selected by an index reaching through a deep
# chain of selects: each is polled, as the index is too deep to track, which is found without
# asking each select whether it is pure. That holds also for a chain of only 8 members, through
# as many selects, so of 17 links.
DEPTH = 100
HOPS = 8

with open(test.top_filename, "w", encoding="utf8") as fh:
    fh.write("interface bus_if (input logic clk);\n")
    fh.write("  clocking cb @(posedge clk);\n  endclocking\nendinterface\n")
    fh.write("class Node;\n  Node m_next[2];\n  int m_k;\nendclass\n")
    fh.write("class Waiter;\n  virtual bus_if m_dyn[];\n  Node m_node;\n")
    fh.write("  int m_q" + "[$]" * DEPTH + ";\n")
    fh.write("  task run_selects(int k);\n")
    fh.write("    @(m_dyn[m_q" + "[k]" * DEPTH + "].cb);\n  endtask\n")
    fh.write("  task run_members(int k);\n")
    fh.write("    @(m_dyn[m_node" + ".m_next[k]" * DEPTH + ".m_k].cb);\n  endtask\n")
    fh.write("  task run_links();\n")
    fh.write("    @(m_dyn[m_node" + ".m_next[0]" * HOPS + ".m_k].cb);\n  endtask\n")
    fh.write("endclass\n")
    fh.write("module t;\n  logic clk = 1'b0;\n  bus_if b (clk);\n  initial begin\n")
    fh.write("    automatic Waiter w = new;\n    w.m_dyn = new[1];\n    w.m_dyn[0] = b;\n")
    fh.write("    fork\n      w.run_selects(0);\n      w.run_members(0);\n      w.run_links();\n")
    fh.write("    join_none\n")
    fh.write("  end\nendmodule\n")

test.compile(verilator_flags2=["--cc", "--timing", "--stats", "--debugi-V3Timing", "4"],
             verilator_make_gmake=False)

test.file_grep(test.compile_log_filename,
               r"Polled, an element selected by an untracked index, wait at \S+:14:")
test.file_grep(test.compile_log_filename,
               r"Polled, an element selected by an untracked index, wait at \S+:17:")
test.file_grep(test.compile_log_filename,
               r"Polled, an element selected by an untracked index, wait at \S+:20:")
test.file_grep(test.stats, r'Timing, event controls on interface events through handles\s+(\d+)',
               0)

test.passes()
