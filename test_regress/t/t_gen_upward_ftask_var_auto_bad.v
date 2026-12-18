// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The leaf of an instance under an automatic function/task, resolved before one under a static
module leaf;
  initial $display("%0d", $bits(f.y));
endmodule

module sa;
  task automatic f();
    logic [12:0] y;
  endtask
  leaf u ();
endmodule

module ss;
  task f();
    logic [6:0] y;
  endtask
  leaf u ();
endmodule

module t;
  sa a ();
  ss s ();
endmodule
