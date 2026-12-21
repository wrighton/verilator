// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// verilator lint_off ALWCOMBORDER
// verilator lint_off LATCH
// verilator lint_off UNOPTFLAT
// A counted loop writes each element of an array before reading it
module sub_elem_loop (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  // A real output keeps the outputs from being cached by the caller
  assign r_out = 0.0;
  int q[127:0];
  always_ff @(posedge clk) for (int i = 0; i < 128; i++) q[i] <= {24'd0, din} + i;
  int a[127:0];
  always_comb begin
    for (int i = 0; i < 128; i++) begin
      a[i] = q[i];
      if (int'(din[6:0]) == i) a[i]++;
    end
  end
  assign dout = a[din[6:0]];
endmodule

// Each element read in the process is written first; the last one is not written
module sub_elem_unrolled (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  // A real output keeps the outputs from being cached by the caller
  assign r_out = 0.0;
  int q[127:0];
  always_ff @(posedge clk) for (int i = 0; i < 128; i++) q[i] <= {24'd0, din} + i;
  int a[15:0];
  int s;
  always_comb begin
    for (int i = 0; i < 15; i++) begin
      a[i] = q[i];
      if (int'(din[3:0]) == i) a[i]++;
    end
    s = a[3];
  end
  assign dout = a[din[3:0]] ^ s;
endmodule

// An array whose size is not a power of two
module sub_elem_odd (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  // A real output keeps the outputs from being cached by the caller
  assign r_out = 0.0;
  int q[127:0];
  always_ff @(posedge clk) for (int i = 0; i < 128; i++) q[i] <= {24'd0, din} + i;
  int a[11:0];
  always_comb begin
    for (int i = 0; i < 12; i++) begin
      a[i] = q[i];
      if (int'(din[3:0]) == i) a[i]++;
    end
  end
  assign dout = a[din[3:0]%12];
endmodule

// A bit read after a write under a condition
module sub_elem_noguard_cond (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  // A real output keeps the outputs from being cached by the caller
  assign r_out = 0.0;
  logic [1:0] v;
  always_comb begin
    v[0] = din[0];
    if (din[7]) v[1] = din[1];
    if (din[6]) v[0] = v[1];
    dout = {30'd0, v[1], v[0]};
  end
endmodule

// A select of several bits, one of them written under a condition
module sub_elem_noguard_overlap (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  // A real output keeps the outputs from being cached by the caller
  assign r_out = 0.0;
  logic [1:0] v;
  always_comb begin
    v[0] = din[0];
    if (din[7]) v[1] = din[1];
    dout = {30'd0, v[1:0]};
  end
endmodule

// The whole variable read after a write of one bit
module sub_elem_noguard_whole (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  // A real output keeps the outputs from being cached by the caller
  assign r_out = 0.0;
  logic [1:0] v;
  always_comb begin
    v[0] = din[0];
    if (din[7]) v[1] = v[0];
    dout = {30'd0, v};
  end
endmodule

// An element written at an index known only at run time
module sub_elem_noguard_dyn (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  // A real output keeps the outputs from being cached by the caller
  assign r_out = 0.0;
  logic [7:0] u[0:3];
  always_comb begin
    u[0] = din;
    u[1] = din;
    u[2] = din;
    u[3] = din;
    u[din[1:0]] = 8'h11;
    if (din[7]) u[1] = u[0];
    dout = {24'd0, u[1]};
  end
endmodule

// Part of an element written before the element is read
module sub_elem_noguard_part (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  // A real output keeps the outputs from being cached by the caller
  assign r_out = 0.0;
  logic [7:0] u[0:1];
  always_comb begin
    u[0] = din;
    u[1][3:0] = din[3:0];
    if (din[0]) u[1][7:4] = u[0][3:0];
    dout = {24'd0, u[1]};
  end
endmodule

// A loop that may stop before writing each element
module sub_elem_noguard_break (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  // A real output keeps the outputs from being cached by the caller
  assign r_out = 0.0;
  int q[127:0];
  always_ff @(posedge clk) for (int i = 0; i < 128; i++) q[i] <= {24'd0, din} + i;
  int a[127:0];
  always_comb begin
    for (int i = 0; i < 128; i++) begin
      if (int'(din[7:1]) == i) break;
      a[i] = q[i];
      if (int'(din[6:0]) == i) a[i]++;
    end
  end
  assign dout = a[din[6:0]];
endmodule

// A loop reading an element other than the one it wrote
module sub_elem_noguard_other (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  // A real output keeps the outputs from being cached by the caller
  assign r_out = 0.0;
  int q[127:0];
  always_ff @(posedge clk) for (int i = 0; i < 128; i++) q[i] <= {24'd0, din} + i;
  int a[127:0];
  always_comb begin
    for (int i = 0; i < 128; i++) begin
      a[i] = q[i];
      if (int'(din[6:0]) == i) a[i] = a[i] + a[127];
    end
  end
  assign dout = a[din[6:0]];
endmodule

// A loop reading an element before writing it
module sub_elem_noguard_first (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  // A real output keeps the outputs from being cached by the caller
  assign r_out = 0.0;
  int q[127:0];
  always_ff @(posedge clk) for (int i = 0; i < 128; i++) q[i] <= {24'd0, din} + i;
  int a[127:0];
  int s;
  always_comb begin
    for (int i = 0; i < 128; i++) begin
      if (int'(din[6:0]) == i) s = a[i];
      a[i] = q[i];
    end
  end
  assign dout = a[din[6:0]] ^ s;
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
  logic [31:0] dout[11];
  real r_out[11];

  sub_elem_loop u_elem_loop (
      .clk,
      .din,
      .dout(dout[0]),
      .r_out(r_out[0])
  );
  sub_elem_unrolled u_elem_unrolled (
      .clk,
      .din,
      .dout(dout[1]),
      .r_out(r_out[1])
  );
  sub_elem_odd u_elem_odd (
      .clk,
      .din,
      .dout(dout[2]),
      .r_out(r_out[2])
  );
  sub_elem_noguard_cond u_elem_noguard_cond (
      .clk,
      .din,
      .dout(dout[3]),
      .r_out(r_out[3])
  );
  sub_elem_noguard_overlap u_elem_noguard_overlap (
      .clk,
      .din,
      .dout(dout[4]),
      .r_out(r_out[4])
  );
  sub_elem_noguard_whole u_elem_noguard_whole (
      .clk,
      .din,
      .dout(dout[5]),
      .r_out(r_out[5])
  );
  sub_elem_noguard_dyn u_elem_noguard_dyn (
      .clk,
      .din,
      .dout(dout[6]),
      .r_out(r_out[6])
  );
  sub_elem_noguard_part u_elem_noguard_part (
      .clk,
      .din,
      .dout(dout[7]),
      .r_out(r_out[7])
  );
  sub_elem_noguard_break u_elem_noguard_break (
      .clk,
      .din,
      .dout(dout[8]),
      .r_out(r_out[8])
  );
  sub_elem_noguard_other u_elem_noguard_other (
      .clk,
      .din,
      .dout(dout[9]),
      .r_out(r_out[9])
  );
  sub_elem_noguard_first u_elem_noguard_first (
      .clk,
      .din,
      .dout(dout[10]),
      .r_out(r_out[10])
  );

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

  // The registers of each block hold the inputs of the previous cycle plus the element index
  always @(negedge clk) begin
    if (cyc > 1) begin
      `checkh(dout[0], {24'd0, din_q} + 32'(din[6:0]) + 1);
      `checkh(dout[1], ((din[3:0] == 4'd15) ? 32'd0 : ({24'd0, din_q} + 32'(din[3:0]) + 1))
                       ^ ({24'd0, din_q} + 32'd3 + 32'(din[3:0] == 4'd3)));
      `checkh(dout[2], {24'd0, din_q} + 32'(din[3:0] % 12) + 32'(din[3:0] < 4'd12));
    end
  end
endmodule
