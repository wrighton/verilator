// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The size of an array not rand is a state value (IEEE 1800-2023 18.4)

// A class has a rand class handle of its own type. Its constraint reads the size of a state array.
class Node;
  rand Node next;
  rand int depth;
  bit [3:0] trail[$];
  constraint c_depth {depth == 2 * trail.size() + 1;}
endclass

module t;
  initial begin
    automatic Node n = new;
    int ok;
    n.next = new;
    n.trail = '{5, 6, 7};
    n.next.trail = '{8};
    repeat (20) begin
      ok = n.randomize();
      `checkd(ok, 1);
      `checkd(n.depth, 7);
      `checkd(n.next.depth, 3);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
