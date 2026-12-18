// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module leaf;
  logic [6:0] r;
  initial begin
    #1 r = f.x;
  end
endmodule

module t;
  task f();
    logic [6:0] x;
  endtask
  leaf u ();
  initial f.x = 5;
endmodule
