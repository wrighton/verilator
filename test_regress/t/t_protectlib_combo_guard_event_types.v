// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A packed type whose members share types many levels deep, so that a search for an event
// in it that looked at each path through the members would not end
typedef logic [7:0] pu0_t;
typedef union packed {pu0_t a, b, c, d, e, f, g, h;} pu1_t;
typedef union packed {pu1_t a, b, c, d, e, f, g, h;} pu2_t;
typedef union packed {pu2_t a, b, c, d, e, f, g, h;} pu3_t;
typedef union packed {pu3_t a, b, c, d, e, f, g, h;} pu4_t;
typedef union packed {pu4_t a, b, c, d, e, f, g, h;} pu5_t;
typedef union packed {pu5_t a, b, c, d, e, f, g, h;} pu6_t;
typedef union packed {pu6_t a, b, c, d, e, f, g, h;} pu7_t;
typedef union packed {pu7_t a, b, c, d, e, f, g, h;} pu8_t;
typedef union packed {pu8_t a, b, c, d, e, f, g, h;} pu9_t;
typedef union packed {pu9_t a, b, c, d, e, f, g, h;} pu10_t;
typedef union packed {pu10_t a, b, c, d, e, f, g, h;} pu11_t;
typedef union packed {pu11_t a, b, c, d, e, f, g, h;} pu12_t;

module sub_eguard_deep (
    input logic clk,
    input logic [7:0] din,
    output logic [7:0] dout,
    output real rout
);
  /*verilator hier_block*/
  // The real output keeps the caller from reusing the results of the combinational update
  assign rout = real'(din);
  pu12_t p;
  logic [7:0] s;
  always @(posedge clk) begin
    p <= din;
    s <= p.a.b.c.d.e.f.g.h.a.b.c.d;
  end
  assign dout = s ^ din;
endmodule

module t (
    input clk
);
  int cyc = 0;
  logic [7:0] din = 0;
  logic [7:0] dout;
  real rout;
  logic [7:0] r_p = 0, r_s = 0;

  // A named event here, in the files every library is verilated from
  event top_ev;
  always begin
    @(posedge clk);
    ->top_ev;
  end

  sub_eguard_deep u_deep (
      .clk(clk),
      .din(din),
      .dout(dout),
      .rout(rout)
  );

  always @(posedge clk) begin
    r_p <= din;
    r_s <= r_p;
    cyc <= cyc + 1;
    // Hold the input for several cycles, so that evaluations repeat with unchanged inputs
    if (cyc % 4 == 0) din <= din + 8'd29;
    if (cyc == 99) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  always @(negedge clk) begin
    `checkh(dout, r_s ^ din);
    `checkh(int'(rout), int'(din));
  end
endmodule
