// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module leaf;
  // A warning, as a generate condition reads its type
  if ($bits(f.x) == 7) begin : g
  end
  // An error elsewhere
  initial $display("%0d", $bits(f.x));
endmodule

module t;
  task automatic f();
    logic [6:0] x;
  endtask
  leaf u ();
endmodule
