// DESCRIPTION: Verilator: Verilog Test module
//
// Tristate drivers of an interface net of an interface instance inside another instance, written
// by several instances of one module bound to it by its dotted name, through an interface port or
// a modport, each keep their own value, also when the instances of one module hold such interface
// instances written from different levels
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  tri w;
  modport mp(inout w);
endinterface

module A (
    ifc p,
    input logic e,
    input logic v
);
  assign p.w = e ? v : 1'bz;
endmodule

module M (
    ifc.mp p,
    input logic e,
    input logic v
);
  assign p.w = e ? v : 1'bz;
endmodule

module B;
  ifc u ();
  ifc um ();
endmodule

// Pulled up, so an undriven net reads 1
interface ifcp;
  tri1 w;
endinterface

module AP (
    ifcp p,
    input logic e,
    input logic v
);
  assign p.w = e ? v : 1'bz;
endmodule

module BP;
  ifcp u ();
endmodule

module P (
    input logic [1:0] e,
    input logic [1:0] v
);
  BP b ();
  AP a1 (
      b.u,
      e[0],
      v[0]
  );
  AP a2 (
      b.u,
      e[1],
      v[1]
  );
endmodule

module t;
  logic [1:0] e, v;
  logic [4:0] pe = '0, pv = '0;
  B b ();
  // p0.b.u is also written from here, p1.b.u only inside p1
  P p0 (
      pe[1:0],
      pv[1:0]
  );
  P p1 (
      pe[3:2],
      pv[3:2]
  );
  AP a3 (
      p0.b.u,
      pe[4],
      pv[4]
  );
  A a1 (
      b.u,
      e[0],
      v[0]
  );
  A a2 (
      b.u,
      e[1],
      v[1]
  );
  M m1 (
      b.um,
      e[0],
      v[0]
  );
  M m2 (
      b.um,
      e[1],
      v[1]
  );
  initial begin
    for (int i = 0; i < 2; ++i) begin
      for (int x = 0; x < 2; ++x) begin
        e = 2'(1 << i);
        v = x[0] ? 2'b11 : 2'b00;
        #1;
        `checkh(b.u.w, x[0]);
        `checkh(b.um.w, x[0]);
      end
    end
    for (int i = 0; i < 5; ++i) begin
      for (int x = 0; x < 2; ++x) begin
        pe = 5'(1 << i);
        pv = x[0] ? 5'b11111 : 5'b00000;
        #1;
        `checkh(p0.b.u.w, (i == 0 || i == 1 || i == 4) ? x[0] : 1'b1);
        `checkh(p1.b.u.w, (i == 2 || i == 3) ? x[0] : 1'b1);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
