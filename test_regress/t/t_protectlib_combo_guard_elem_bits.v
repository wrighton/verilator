// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each bit read is written whole first, under a condition only after an unconditional write
module sub_bits_cond (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  // A real output keeps the outputs from being cached by the caller
  assign r_out = 0.0;
  logic [7:0] q;
  always_ff @(posedge clk) q <= din + 8'd1;
  logic [3:0] v;
  always_comb begin
    v[2] = q[5] & din[1];
    v[0] = din[0] ^ q[3];
    if (din[7]) v[2] = v[0] | q[6];
    dout = {30'd0, v[2], v[0]};
  end
endmodule

// Bits read in both branches of a condition
module sub_bits_else (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  assign r_out = 0.0;
  logic [7:0] q;
  always_ff @(posedge clk) q <= din + 8'd1;
  logic [6:0] v;
  always_comb begin
    v[5] = q[5] ^ din[2];
    v[1] = din[0] | q[3];
    v[3] = q[1];
    if (din[7]) v[3] = v[5] ^ v[1];
    else v[5] = v[3];
    dout = {29'd0, v[5], v[3], v[1]};
  end
endmodule

// A loop over each bit, which is unrolled
module sub_bits_loop (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  assign r_out = 0.0;
  logic [7:0] q;
  always_ff @(posedge clk) q <= din + 8'd1;
  logic [7:0] v;
  always_comb begin
    for (int i = 0; i < 8; i++) begin
      v[i] = din[i] ^ q[i];
      if (din[7]) v[i] = ~v[i];
    end
    dout = {30'd0, v[3], v[6]};
  end
endmodule

// verilator lint_off ALWCOMBORDER
// verilator lint_off LATCH
// verilator lint_off UNOPTFLAT
// A bit read before it is written
module sub_bits_noguard_prior (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  assign r_out = 0.0;
  logic [7:0] q;
  always_ff @(posedge clk) q <= din + 8'd1;
  logic [3:0] v;
  always_comb begin
    v[2] = v[0] ^ din[1];
    v[0] = din[0] ^ q[3];
    dout = {30'd0, v[2], v[0]};
  end
endmodule

// A bit read after a write under a condition only
module sub_bits_noguard_cond (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  assign r_out = 0.0;
  logic [7:0] q;
  always_ff @(posedge clk) q <= din + 8'd1;
  logic [3:0] v;
  always_comb begin
    v[0] = din[0] ^ q[3];
    if (din[7]) v[2] = q[5];
    dout = {30'd0, v[2], v[0]};
  end
endmodule

// A select of several bits
module sub_bits_noguard_multi (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  assign r_out = 0.0;
  logic [7:0] q;
  always_ff @(posedge clk) q <= din + 8'd1;
  logic [3:0] v;
  always_comb begin
    v[2] = q[5] & din[1];
    v[3] = din[0] ^ q[3];
    if (din[7]) v[2] = v[3] | q[6];
    dout = {30'd0, v[3:2]};
  end
endmodule
// verilator lint_on UNOPTFLAT
// verilator lint_on LATCH
// verilator lint_on ALWCOMBORDER

module t (
    input logic clk
);
  int cyc = 0;
  logic [7:0] din = 8'd0;
  logic [7:0] din_q = 8'd0;
  logic [31:0] dout[6];
  real r_out[6];

  sub_bits_cond u_cond (
      .clk,
      .din,
      .dout(dout[0]),
      .r_out(r_out[0])
  );
  sub_bits_else u_else (
      .clk,
      .din,
      .dout(dout[1]),
      .r_out(r_out[1])
  );
  sub_bits_loop u_loop (
      .clk,
      .din,
      .dout(dout[2]),
      .r_out(r_out[2])
  );
  sub_bits_noguard_prior u_prior (
      .clk,
      .din,
      .dout(dout[3]),
      .r_out(r_out[3])
  );
  sub_bits_noguard_cond u_ncond (
      .clk,
      .din,
      .dout(dout[4]),
      .r_out(r_out[4])
  );
  sub_bits_noguard_multi u_multi (
      .clk,
      .din,
      .dout(dout[5]),
      .r_out(r_out[5])
  );

  function automatic logic [31:0] cond_exp(logic [7:0] d, logic [7:0] q);
    logic v0 = d[0] ^ q[3];
    logic v2 = d[7] ? (v0 | q[6]) : (q[5] & d[1]);
    return {30'd0, v2, v0};
  endfunction

  function automatic logic [31:0] else_exp(logic [7:0] d, logic [7:0] q);
    logic v5 = q[5] ^ d[2];
    logic v1 = d[0] | q[3];
    logic v3 = q[1];
    if (d[7]) v3 = v5 ^ v1;
    else v5 = v3;
    return {29'd0, v5, v3, v1};
  endfunction

  function automatic logic [31:0] loop_exp(logic [7:0] d, logic [7:0] q);
    logic [7:0] v = d ^ q;
    if (d[7]) v = ~v;
    return {30'd0, v[3], v[6]};
  endfunction

  always @(posedge clk) begin
    din_q <= din;
    ++cyc;
    // Hold the inputs for several cycles, then change them
    if (cyc % 3 == 0) din <= din * 8'd37 + 8'd11;
    if (cyc == 99) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // The register of each block holds the inputs of the previous cycle plus one
  always @(negedge clk) begin
    if (cyc > 1) begin
      `checkh(dout[0], cond_exp(din, din_q + 8'd1));
      `checkh(dout[1], else_exp(din, din_q + 8'd1));
      `checkh(dout[2], loop_exp(din, din_q + 8'd1));
    end
  end
endmodule
