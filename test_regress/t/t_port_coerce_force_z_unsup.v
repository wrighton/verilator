// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An input port its module drives, left unconnected, has no net to resolve a driver there that
// may drive z with a force of the port through a hierarchical reference, nor to carry a forced
// value that may be z

module sub (
    input wire [3:0] r
);
  logic en = 1'b1;
  logic [3:0] src = 4'h6;
  assign r = en ? src : 'z;
endmodule

module subv (
    input wire [3:0] r
);
  logic [3:0] src = 4'h6;
  assign r = src;
endmodule

module t;
  sub x (.r());
  subv y (.r());
  initial begin
    force x.r = 4'hd;
    force y.r = 4'bzz01;
    #1;
    release x.r;
    release y.r;
  end
endmodule
