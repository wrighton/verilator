// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

typedef struct packed {
  logic [83:0] pay;
  logic [1:0] par;
} wpar_t;

module t (
    input logic clk,
    input logic [83:0] din,
    input logic load,
    output logic [85:0] dout,
    output logic [7:0] status,
    output real rout
);
  sub u (.*);
endmodule

module sub (
    input logic clk,
    input logic [83:0] din,
    input logic load,
    output logic [85:0] dout,
    output logic [7:0] status,
    output real rout
);
  /*verilator hier_block*/
  // A write through the VPI of the state of the block runs its update again
  logic [7:0] cfg  /*verilator public_flat_rw*/ = 8'h11;
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_ff @(posedge clk) if (load) cfg <= din[7:0];
  assign status = cfg ^ din[15:8];
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] ^= din[i];
  end
  assign dout = w;
endmodule
