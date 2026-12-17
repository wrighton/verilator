// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class NBox;
  int v;
endclass

// A library without timing whose nonblocking assignment to a class member is committed
// through the queue of such assignments, which an evaluation empties before it returns.
// Its real output keeps the caller from reusing the results of its combinational update.
module sub_nguard_member (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real rout
);
  /*verilator hier_block*/
  assign rout = real'(din);
  NBox b = new;
  logic [31:0] o = 0;
  always @(posedge clk) begin
    b.v <= b.v + int'(din);
    o <= b.v;
  end
  assign dout = o ^ {24'd0, din};
endmodule

module t (
    input clk
);
  int cyc = 0;
  logic [7:0] din = 0;
  logic [31:0] dout;
  real rout;

  sub_nguard_member u_member (
      .clk(clk),
      .din(din),
      .dout(dout),
      .rout(rout)
  );

  // Reference copy of the library's logic
  NBox r_b = new;
  logic [31:0] r_o = 0;
  always @(posedge clk) begin
    r_b.v <= r_b.v + int'(din);
    r_o <= r_b.v;
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    // Hold the input for several cycles, so that evaluations repeat with unchanged inputs
    if (cyc % 4 == 0) din <= din + 8'd29;
    if (cyc == 99) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  always @(negedge clk) begin
    `checkh(dout, r_o ^ {24'd0, din});
    `checkh(int'(rout), int'(din));
  end
endmodule
