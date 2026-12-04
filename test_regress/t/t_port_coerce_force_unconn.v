// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An input port driven inside its interface or module, left unconnected, is forced and released
// through a hierarchical reference (IEEE 1800-2023 10.6.2, 23.3.3.2): the force overrides the
// port's driver, and after the release the port takes its driver's value again. A port whose
// driver writes only some bits keeps the other bits floating, and an instance of another
// specialization connecting the port still drives its net. A case comparison in the module of
// such a port that is not forced, with a value or with z, sees its driver's value, as does a
// read of such a port whose driver may be z. A port whose driver has a z only where a constant
// condition never selects it, or read only in the index of a case comparison with z, is forced
// as any other.

interface ifc #(
    bit DRIVE = 1,
    bit [6:0] INIT = 7'h55
) (
    input logic [6:0] r,
    input logic [6:0] p
);
  logic [6:0] src = INIT;
  if (DRIVE) begin : g
    assign r = src;
  end
  assign p[2:0] = src[2:0];
endinterface

module sub (
    input logic [6:0] r
);
  logic [6:0] src = 7'h2a;
  assign r = src;
endmodule

module mz #(
    int KIND = 0
) (
    input wire [6:0] r,
    output logic hit,
    output logic hz
);
  localparam logic [6:0] ZP = 'z;
  localparam logic [4:0] ZP5 = 'z;
  logic [6:0] src = 7'h2a;
  wire [6:0] w2 = 7'h01;
  assign r = src;
  always_comb hit = (r === 7'h2a);
  if (KIND == 0) begin : g_literal
    always_comb hz = (r === 7'bzzzzzzz);
  end else if (KIND == 1) begin : g_param
    always_comb hz = (r === ZP);
  end else if (KIND == 2) begin : g_replicate
    always_comb hz = !(r !== {7{1'bz}});
  end else if (KIND == 3) begin : g_left
    always_comb hz = (7'bzzzzzzz === r);
  end else if (KIND == 4) begin : g_concat
    always_comb hz = (r === {1'b0, 6'bzzzzzz});
  end else if (KIND == 5) begin : g_extend
    always_comb hz = (r === 7'(ZP5));
  end else begin : g_mixed
    always_comb hz = (r === {w2[0], 6'bzzzzzz});
  end
endmodule

module mzs (
    input wire signed [6:0] r,
    output logic hz
);
  localparam logic signed [4:0] ZS5 = 'z;
  logic signed [6:0] src = 7'sh2a;
  assign r = src;
  always_comb hz = (r === 7'(ZS5));
endmodule

module mzd #(
    int KIND = 0,
    bit USE_Z = 1'b1,
    int MODE = 0
) (
    input wire [6:0] r
);
  localparam logic [13:0] ZW = {7'bzzzzzzz, 7'h2a};
  localparam logic [13:0] VW = {7'h15, 7'h2a};
  logic en = 1'b1;
  logic iv = 1'b1;
  logic [6:0] src = 7'h2a;
  logic [3:0] s4 = 4'ha;
  if (KIND == 0) begin : g_cond
    assign r = en ? src : 'z;
  end else if (KIND == 1) begin : g_concat
    assign r = {src[6:4], en ? src[3:0] : 4'bzzzz};
  end else if (KIND == 2) begin : g_or
    assign r = (en ? src : 7'bzzzzzzz) | 7'h00;
  end else if (KIND == 3) begin : g_select
    assign r = en ? src : ZW[13:7];
  end else if (KIND == 4) begin : g_extend
    assign r = 7'(en ? s4 : 4'bzzzz);
  end else if (KIND == 5) begin : g_param_cond
    assign r = !USE_Z ? src : (en ? src : 'z);
  end else if (KIND == 6) begin : g_param_unselected
    assign r = USE_Z ? (en ? src : 'z) : src;
  end else if (KIND == 7) begin : g_const_unselected
    assign r = 1'b0 ? 'z : src;
  end else if (KIND == 8) begin : g_compare_unselected
    assign r = (MODE == 2) ? (en ? src : 'z) : src;
  end else if (KIND == 9) begin : g_and_unselected
    assign r = (USE_Z && MODE == 2) ? (en ? src : 'z) : src;
  end else if (KIND == 10) begin : g_bits_unselected
    assign r = ($bits(src) > 8) ? (en ? src : 'z) : src;
  end else if (KIND == 11) begin : g_select_unselected
    assign r = en ? ZW[6:0] : src;
  end else if (KIND == 12) begin : g_param_z
    assign r = ZW[13:7];
  end else if (KIND == 13) begin : g_concat_param_z
    assign r = {src[6:4], ZW[10:7]};
  end else if (KIND == 14) begin : g_variable_select_z
    assign r = en ? src : ZW[iv*7+:7];
  end else begin : g_variable_select
    assign r = en ? src : VW[iv*7+:7];
  end
endmodule

module mzx (
    input wire [6:0] r
);
  logic [6:0] src = 7'h2a;
  assign r = src;
endmodule

module mzi (
    input wire [6:0] r,
    output logic hz
);
  logic [6:0] src = 7'h2a;
  assign r = src;
  wire [7:0] w = 8'ha5;
  always_comb hz = (w[r[2:0]] === 1'bz);
endmodule

module t;
  wire [6:0] cw;
  wire [6:0] cp;
  ifc #(.DRIVE(1), .INIT(7'h66)) c (.r(cw), .p(cp));
  ifc #(.DRIVE(1)) a (.r(), .p());
  // verilator lint_off PINMISSING
  ifc #(.DRIVE(1)) b ();
  sub m ();
  // verilator lint_on PINMISSING
  sub n (.r());
  logic [13:0] zv;
  mz #(.KIND(6)) z6 (
      .r(),
      .hit(zv[13]),
      .hz(zv[12])
  );
  mz #(.KIND(5)) z5 (
      .r(),
      .hit(zv[11]),
      .hz(zv[10])
  );
  mz #(.KIND(0)) z0 (
      .r(),
      .hit(zv[9]),
      .hz(zv[8])
  );
  mz #(.KIND(1)) z1 (
      .r(),
      .hit(zv[7]),
      .hz(zv[6])
  );
  mz #(.KIND(2)) z2 (
      .r(),
      .hit(zv[5]),
      .hz(zv[4])
  );
  mz #(.KIND(3)) z3 (
      .r(),
      .hit(zv[3]),
      .hz(zv[2])
  );
  mz #(.KIND(4)) z4 (
      .r(),
      .hit(zv[1]),
      .hz(zv[0])
  );
  logic zsh;
  mzs zs (
      .r(),
      .hz(zsh)
  );
  mzd #(.KIND(0)) d0 (.r());
  mzd #(.KIND(1)) d1 (.r());
  mzd #(.KIND(2)) d2 (.r());
  mzd #(.KIND(3)) d3 (.r());
  mzd #(.KIND(4)) d4 (.r());
  mzd #(.KIND(5)) d5 (.r());
  mzd #(.KIND(6), .USE_Z(1'b0)) d6 (.r());
  mzd #(.KIND(7)) d7 (.r());
  mzd #(.KIND(6)) d6s (.r());
  mzd #(.KIND(8)) d8 (.r());
  mzd #(.KIND(9)) d9 (.r());
  mzd #(.KIND(10)) d10 (.r());
  mzd #(.KIND(11)) d11 (.r());
  mzd #(.KIND(12)) d12 (.r());
  mzd #(.KIND(13)) d13 (.r());
  mzd #(.KIND(14)) d14 (.r());
  mzd #(.KIND(15)) d15 (.r());
  mzx xz (.r());
  wire xzz = (xz.r === 7'bzzzzzzz);
  logic zih;
  mzi zi (
      .r(),
      .hz(zih)
  );

  initial begin
    #1;
    `checkh(a.r, 7'h55);
    `checkh(m.r, 7'h2a);
    `checkh(a.p, 7'bzzzz101);
    `checkh(cw, 7'h66);
    `checkh(cp, 7'bzzzz110);
    `checkh(zv, 14'b10101010101010);
    `checkh(zs.r, 7'sh2a);
    `checkh(zsh, 1'b0);
    `checkh(d0.r, 7'h2a);
    `checkh(d1.r, 7'h2a);
    `checkh(d2.r, 7'h2a);
    `checkh(d3.r, 7'h2a);
    `checkh(d4.r, 7'h0a);
    `checkh(d5.r, 7'h2a);
    `checkh(d6.r, 7'h2a);
    `checkh(d7.r, 7'h2a);
    `checkh(d6s.r, 7'h2a);
    `checkh(d8.r, 7'h2a);
    `checkh(d9.r, 7'h2a);
    `checkh(d10.r, 7'h2a);
    `checkh(d11.r, 7'h2a);
    `checkh(d12.r, 7'bzzzzzzz);
    `checkh(d13.r, 7'b010zzzz);
    `checkh(d14.r, 7'h2a);
    `checkh(d15.r, 7'h2a);
    `checkh(xz.r, 7'h2a);
    `checkh(xzz, 1'b0);
    `checkh(zi.r, 7'h2a);
    `checkh(zih, 1'b0);
    force d6.r = 7'h16;
    force d7.r = 7'h17;
    force d8.r = 7'h18;
    force d9.r = 7'h19;
    force d10.r = 7'h1a;
    force d11.r = 7'h1b;
    force d15.r = 7'h1d;
    force xz.r = 7'h1c;
    force zi.r = 7'h13;
    force a.r = 7'h03;
    force b.r = 7'h04;
    force m.r = 7'h05;
    force n.r = 7'h06;
    #1;
    `checkh(a.r, 7'h03);
    `checkh(b.r, 7'h04);
    `checkh(m.r, 7'h05);
    `checkh(n.r, 7'h06);
    `checkh(d6.r, 7'h16);
    `checkh(d7.r, 7'h17);
    `checkh(d8.r, 7'h18);
    `checkh(d9.r, 7'h19);
    `checkh(d10.r, 7'h1a);
    `checkh(d11.r, 7'h1b);
    `checkh(d15.r, 7'h1d);
    `checkh(xz.r, 7'h1c);
    `checkh(zi.r, 7'h13);
    `checkh(zih, 1'b0);
    release d6.r;
    release d7.r;
    release d8.r;
    release d9.r;
    release d10.r;
    release d11.r;
    release d15.r;
    release xz.r;
    release zi.r;
    release a.r;
    release b.r;
    release m.r;
    release n.r;
    #1;
    `checkh(a.r, 7'h55);
    `checkh(b.r, 7'h55);
    `checkh(m.r, 7'h2a);
    `checkh(n.r, 7'h2a);
    a.src = 7'h11;
    m.src = 7'h22;
    #1;
    `checkh(a.r, 7'h11);
    `checkh(m.r, 7'h22);
    `checkh(d6.r, 7'h2a);
    `checkh(d7.r, 7'h2a);
    `checkh(d8.r, 7'h2a);
    `checkh(d11.r, 7'h2a);
    `checkh(xz.r, 7'h2a);
    `checkh(zi.r, 7'h2a);
    z0.src = 7'h15;
    z5.src = 7'h15;
    z6.src = 7'h15;
    z1.src = 7'h15;
    z2.src = 7'h15;
    z3.src = 7'h15;
    z4.src = 7'h15;
    d0.en = 1'b0;
    d6s.en = 1'b0;
    d14.en = 1'b0;
    #1;
    `checkh(z4.r, 7'h15);
    `checkh(zv, 14'b00000000000000);
    `checkh(d0.r, 7'bzzzzzzz);
    `checkh(d6s.r, 7'bzzzzzzz);
    `checkh(d14.r, 7'bzzzzzzz);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
