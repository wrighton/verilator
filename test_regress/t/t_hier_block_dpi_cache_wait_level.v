// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A process in a 'wait' goes on in the same resumption as the process making its condition true,
// so what it writes does not run the logic reading it. The next evaluation gives the output the
// new value, so must not be left out though the inputs are the same.
module level (
    input [7:0] x,
    input [7:0] mask,
    output logic [7:0] y
);
  /*verilator hier_block*/
  logic [7:0] seen = 0;
  int pending = 0;
  initial forever begin
    @(x);
    pending = pending + 1;
  end
  initial forever begin
    wait (pending > 0);
    seen = x;
    pending = 0;
  end
  assign y = seen ^ mask;
endmodule

// Waits for an input, so its results are reused
module ready (
    input clk,
    input go,
    input [7:0] x,
    input [7:0] mask,
    output logic [7:0] y
);
  /*verilator hier_block*/
  logic [7:0] seen = 0;
  initial forever begin
    wait (go);
    seen = x;
    @(posedge clk);
  end
  assign y = seen ^ mask;
endmodule

module t (
    input clk,
    input go,
    input n1,
    input n2,
    input [7:0] x,
    output [7:0] y_level,
    output [7:0] y_ready
);
  // Waits here, too, so the model using the blocks links what that needs
  logic started = 0;
  initial begin
    @(posedge clk);
    started = 1;
  end
  // Computed again when n1 and n2 change, with the same value
  wire [7:0] mask = {8{n1 ^ n2}};
  level u_level (
      .x,
      .mask,
      .y(y_level)
  );
  ready u_ready (
      .clk,
      .go,
      .x,
      .mask,
      .y(y_ready)
  );
endmodule
