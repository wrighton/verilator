// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The instantiating module's generate block of the name, the module above it a task
module leafg;
  initial $display("%0d", $bits(f.x));
endmodule

module qg;
  if (1) begin : f
    logic [8:0] x;
  end
  leafg u ();
endmodule

module t;
  task f();
    logic [6:0] x;
  endtask
  qg g ();
  leafg c ();
endmodule
