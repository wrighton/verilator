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
// such a port that is not forced sees its driver's value.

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

// A port that an instance connects keeps its lowering at every instance: here not coerced, as
// an instance connects a variable, and its own driver drives the net, otherwise only driven z,
// that another instance connects, whether or not a case comparison reads the port
module mh (
    input wire [6:0] r,
    output logic hit
);
  logic [6:0] src = 7'h2a;
  assign r = src;
  always_comb hit = (r === 7'h2a);
endmodule

module mhw;
  logic [6:0] v = 7'h11;
  wire [6:0] n = 'z;
  logic h1, h2;
  mh a (.r(v), .hit(h1));
  mh b (.r(n), .hit(h2));
endmodule

module mz (
    input wire [6:0] r,
    output logic hit,
    output logic hz
);
  logic [6:0] src = 7'h2a;
  assign r = src;
  always_comb hit = (r === 7'h2a);
  always_comb hz = (r === 7'bzzzzzzz);
endmodule

module t;
  mhw w ();
  wire [6:0] cw;
  wire [6:0] cp;
  ifc #(.DRIVE(1), .INIT(7'h66)) c (.r(cw), .p(cp));
  ifc #(.DRIVE(1)) a (.r(), .p());
  // verilator lint_off PINMISSING
  ifc #(.DRIVE(1)) b ();
  sub m ();
  // verilator lint_on PINMISSING
  sub n (.r());
  logic zh, zz;
  mz z (
      .r(),
      .hit(zh),
      .hz(zz)
  );

  initial begin
    #1;
    `checkh(a.r, 7'h55);
    `checkh(m.r, 7'h2a);
    `checkh(a.p, 7'bzzzz101);
    `checkh(cw, 7'h66);
    `checkh(cp, 7'bzzzz110);
    `checkh(w.b.r === 7'h2a, 1'b1);
    `checkh(w.n, 7'h2a);
    force a.r = 7'h03;
    force b.r = 7'h04;
    force m.r = 7'h05;
    force n.r = 7'h06;
    #1;
    `checkh(a.r, 7'h03);
    `checkh(b.r, 7'h04);
    `checkh(m.r, 7'h05);
    `checkh(n.r, 7'h06);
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
    `checkh({zh, zz}, 2'b10);
    z.src = 7'h15;
    #1;
    `checkh(z.r, 7'h15);
    `checkh({zh, zz}, 2'b00);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
