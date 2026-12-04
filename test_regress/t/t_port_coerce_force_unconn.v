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
// specialization connecting the port still drives its net.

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

  initial begin
    #1;
    `checkh(a.r, 7'h55);
    `checkh(m.r, 7'h2a);
    `checkh(a.p, 7'bzzzz101);
    `checkh(cw, 7'h66);
    `checkh(cp, 7'bzzzz110);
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
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
