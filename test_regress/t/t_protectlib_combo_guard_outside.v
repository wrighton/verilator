// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Libraries whose combinational update is not guarded, as code an evaluation does not schedule
// sees what a skipped evaluation would have changed: a final block reading a sampled value, which
// no evaluation samples again before it, a public task, which may write the state or enqueue a
// nonblocking assignment between evaluations, and input logic copying an object, which is a new
// object at each evaluation. Each real output keeps the caller from reusing the results of the
// combinational update.

module sub_onoguard_final (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real rout
);
  /*verilator hier_block*/
  logic [7:0] r = 0;
  assign rout = real'(din);
  always_ff @(posedge clk) r <= din;
  assign dout = {24'd0, r} ^ {24'd0, din};
  final if ($sampled(r) !== r) $write("[%0t] sampled %0d of %0d\n", $time, $sampled(r), r);
endmodule

module sub_onoguard_public (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real rout
);
  /*verilator hier_block*/
  logic [7:0] x = 0;
  assign rout = real'(din);
  task automatic set_x(input logic [7:0] v);
    /*verilator public*/
    x <= v;
  endtask
  assign dout = {24'd0, x} ^ {24'd0, din};
endmodule

class OBox;
  int v;
endclass

module sub_onoguard_copy (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real rout
);
  /*verilator hier_block*/
  OBox src = new;
  OBox obj;
  OBox saved;
  assign rout = real'(din);
  always_comb begin
    if (din[0]) obj = new src;
    else obj = null;
  end
  always @(posedge clk) saved = obj;
  assign dout = {31'd0, saved == obj} ^ {24'd0, din};
endmodule

module t (
    input clk
);
  int cyc = 0;
  logic [7:0] din = 0;
  logic [31:0] final_out, public_out, copy_out;
  real rout[3];

  sub_onoguard_final u_final (
      .clk(clk),
      .din(din),
      .dout(final_out),
      .rout(rout[0])
  );
  sub_onoguard_public u_public (
      .clk(clk),
      .din(din),
      .dout(public_out),
      .rout(rout[1])
  );
  sub_onoguard_copy u_copy (
      .clk(clk),
      .din(din),
      .dout(copy_out),
      .rout(rout[2])
  );

  // Reference copy of the first library's logic
  logic [7:0] r = 0;
  always_ff @(posedge clk) r <= din;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 49) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // Hold the input for several cycles, so that evaluations repeat with unchanged inputs
  always @(negedge clk) if (cyc % 4 == 0) din <= din + 8'd29;

  always @(negedge clk) begin
    `checkh(final_out, {24'd0, r} ^ {24'd0, din});
    `checkh(public_out, {24'd0, din});
  end
endmodule
