// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A library whose combinational update may skip its evaluation unless an option or a
// construct below makes a repeated evaluation observable
module sub (
    input logic clk,
    input logic [7:0] din,
    output logic [7:0] dout,
    output logic [7:0] q,
    output real r_out
);
`ifdef T_EVENT
  event ev;
  always @(posedge clk) begin
    ->ev;
  end
  always @(ev) q = din;
`elsif T_DISABLE
  always_comb begin
    q = din;
    begin : clear
      if (din[0]) disable clear;
      q = 8'd0;
    end
  end
`else
  always_ff @(posedge clk) q <= din;
`endif
  assign dout = din ^ 8'h3c;
  assign r_out = 0.0;
endmodule

// A library whose combinational results the caller reuses, so its update is not guarded
module sub_cached (
    input logic [7:0] din,
    output logic [7:0] dout
);
  assign dout = din ^ 8'h3c;
endmodule
