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

# Many combinational readers through a virtual interface, each reading twice, directly and in
# functions, a member of its own that has a blocking and a nonblocking assignment. And as many of
# one member of many instances.
N = 64
test.top_filename = f"{test.obj_dir}/t_interface_virtual_nba_scale_comb.v"
with open(test.top_filename, "w", encoding="utf8") as f:
    f.write("interface ifc;\n"
            "  logic [14:0] c;\n"
            "  logic [14:0] s = 0;\n")
    for k in range(N):
        f.write(f"  logic [14:0] q{k} = 0;\n"
                f"  function automatic logic [14:0] f{k}();\n"
                "    // verilator no_inline_task\n"
                f"    return q{k};\n"
                "  endfunction\n")
    f.write("endinterface\n"
            "interface ifc2;\n"
            "  logic [14:0] p = 0;\n"
            "endinterface\n"
            "class Reader;\n")
    for k in range(N):
        f.write(f"  static function logic [14:0] f{k}(virtual ifc h);\n"
                f"    return h.f{k}();\n"
                "  endfunction\n"
                f"  static function logic [14:0] g{k}(virtual ifc h);\n"
                f"    return f{k}(h) ^ h.q{k};\n"
                "  endfunction\n")
    f.write("endclass\n")
    f.write(f"module t (input clk, input logic [14:0] d, output logic [14:0] o[{N}],\n"
            f"          output logic [14:0] o2[{N}],\n"
            "          output logic [14:0] oc, output logic [14:0] os);\n"
            "  ifc i ();\n"
            "  ifc j ();\n"
            "  virtual ifc v = i;\n"
            "  always_comb i.c = d;\n"
            "  always_comb oc = v.c ^ v.q0 ^ v.q1;\n"
            "  always @(posedge clk) i.s <= d;\n"
            "  always_comb os = v.s ^ j.q0;\n"
            "  // verilator lint_off BLKANDNBLK\n")
    for k in range(N):
        f.write("  always @(posedge clk) begin\n"
                f"    v.q{k} = d + 15'({k});\n"
                f"    v.q{k} <= d ^ 15'({k});\n"
                "  end\n"
                f"  always_comb o[{k}] = v.q{k} ^ Reader::g{k}(v);\n"
                f"  ifc2 i{k} ();\n"
                f"  virtual ifc2 v{k} = i{k};\n"
                f"  always @(posedge clk) i{k}.p <= d ^ 15'({k});\n"
                f"  always_comb o2[{k}] = v{k}.p;\n")
    f.write("endmodule\n")

test.compile(verilator_flags2=['--stats', '-Wno-UNOPTTHREADS'], threads=(2 if test.vltmt else 1))

# One commit makes the nonblocking assignments of all members also assigned with '=', in both
# instances, and has one barrier with an edge for each member each logic reads. The commit of 's'
# has another. The commits of 'p', one for each instance, share a third, with an edge to each
# reader. The writer of 'c' is no commit.
test.file_grep(test.stats, r'Scheduling, virtual interface read barriers\s+(\d+)', 3)
test.file_grep(test.stats, r'Scheduling, virtual interface read barrier edges\s+(\d+)',
               (1 + N + 2) + (1 + 1) + (N + N))
# The blocking assignment to each 'q' adds three, to order it before the commit
test.file_grep(test.stats, r'Scheduling, virtual interface read barrier move edges\s+(\d+)',
               (1 + N + 2) + (1 + 1) + (N + N) + 3 * N)

# The call graph is searched from the functions the logic calls, not from those these call. Each
# method of the interface is in both instances.
test.file_grep(test.stats, r'Scheduling, virtual interface read call graph steps\s+(\d+)', 34 * N)

# Members read through a virtual interface keep their shadow variable
test.file_grep(test.stats, r'Optimizations, Lifetime postassign deletions\s+(\d+)', 0)

test.passes()
