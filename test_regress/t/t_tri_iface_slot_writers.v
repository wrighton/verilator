// DESCRIPTION: Verilator: Verilog Test module
//
// Tristate drivers of interface nets of several instances of one module writing one interface
// instance through the same path, through an interface port or down from the top, each instance
// an independent driver: of strengths of their own, in a generate loop, below modules of their
// own, with the interface instance in instances of a module of its own, and driving bits of a
// vector
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface sif;
  // Pulled up, so an undriven net reads 1
  tri1 d;
  tri0 [3:0] b;
  // Not pulled, as a pull is stronger than a weak driver
  tri ds;
endinterface

module A (
    sif p,
    input logic e,
    input logic v
);
  assign p.d = e ? v : 1'bz;
endmodule

// A strong and a weak driver of one net
module S (
    sif p,
    input logic es,
    input logic vs,
    input logic ew,
    input logic vw
);
  assign p.ds = es ? vs : 1'bz;
  assign (weak0, weak1) p.ds = ew ? vw : 1'bz;
endmodule

// A driver of some bits of a vector
module V (
    sif p,
    input logic e,
    input logic [1:0] v,
    input logic hi
);
  assign p.b = !e ? 4'bzzzz : hi ? {v, 2'bzz} : {2'bzz, v};
endmodule

module Mid (
    sif q,
    input logic e,
    input logic v
);
  A a (
      .p(q),
      .e(e),
      .v(v)
  );
endmodule

// Holds an interface instance two instances of Mid write through A
module H (
    input logic [1:0] e,
    input logic [1:0] v,
    output logic d
);
  sif uh ();
  Mid m0 (
      .q(uh),
      .e(e[0]),
      .v(v[0])
  );
  Mid m1 (
      .q(uh),
      .e(e[1]),
      .v(v[1])
  );
  assign d = uh.d;
endmodule

// Writes the interface instance down from the top
module T (
    input logic e,
    input logic v
);
  assign t.ut.d = e ? v : 1'bz;
endmodule

module t;
  localparam int N = 4;
  logic [2:0] ea = 0, va = 0;
  logic [1:0] es = 0, vs = 0, ew = 0, vw = 0;
  logic [N-1:0] eg = 0, vg = 0;
  logic [3:0] eh = 0, vh = 0;
  logic [1:0] et = 0, vt = 0;
  logic [1:0] ev = 0, hv = 0;
  logic [3:0] vv = 0;
  wire hd0, hd1;

  sif u0 ();
  sif us ();
  sif ug ();
  sif ut ();
  sif uv ();

  // Three instances of A on u0
  A a0 (
      .p(u0),
      .e(ea[0]),
      .v(va[0])
  );
  A a1 (
      .p(u0),
      .e(ea[1]),
      .v(va[1])
  );
  A a2 (
      .p(u0),
      .e(ea[2]),
      .v(va[2])
  );
  // Strengths of each instance
  S s0 (
      .p(us),
      .es(es[0]),
      .vs(vs[0]),
      .ew(ew[0]),
      .vw(vw[0])
  );
  S s1 (
      .p(us),
      .es(es[1]),
      .vs(vs[1]),
      .ew(ew[1]),
      .vw(vw[1])
  );
  // A generate loop
  for (genvar i = 0; i < N; ++i) begin : g
    A ag (
        .p(ug),
        .e(eg[i]),
        .v(vg[i])
    );
  end
  // The interface instance held by two instances of H
  H h0 (
      .e(eh[1:0]),
      .v(vh[1:0]),
      .d(hd0)
  );
  H h1 (
      .e(eh[3:2]),
      .v(vh[3:2]),
      .d(hd1)
  );
  // Down from the top
  T t0 (
      .e(et[0]),
      .v(vt[0])
  );
  T t1 (
      .e(et[1]),
      .v(vt[1])
  );
  // Bits of a vector
  V v0 (
      .p(uv),
      .e(ev[0]),
      .v(vv[1:0]),
      .hi(hv[0])
  );
  V v1 (
      .p(uv),
      .e(ev[1]),
      .v(vv[3:2]),
      .hi(hv[1])
  );

  initial begin
    #1;
    `checkh(u0.d, 1'b1);
    `checkh(ug.d, 1'b1);
    `checkh(hd0, 1'b1);
    `checkh(hd1, 1'b1);
    `checkh(ut.d, 1'b1);
    `checkh(uv.b, 4'b0000);
    // Each instance of A alone, then two driving the same value
    for (int i = 0; i < 3; ++i) begin
      ea = 3'b001 << i;
      va = 0;
      #1 `checkh(u0.d, 1'b0);
      va = 3'b111;
      #1 `checkh(u0.d, 1'b1);
    end
    ea = 3'b110;
    va = 3'b000;
    #1 `checkh(u0.d, 1'b0);
    ea = 0;
    // A strong driver of one instance over a weak one of another, either way, and weak ones
    es = 2'b01;
    vs = 2'b00;
    ew = 2'b10;
    vw = 2'b10;
    #1 `checkh(us.ds, 1'b0);
    es = 2'b10;
    vs = 2'b10;
    ew = 2'b01;
    vw = 2'b00;
    #1 `checkh(us.ds, 1'b1);
    es = 2'b00;
    ew = 2'b10;
    vw = 2'b10;
    #1 `checkh(us.ds, 1'b1);
    ew = 2'b11;
    vw = 2'b00;
    #1 `checkh(us.ds, 1'b0);
    es = 0;
    ew = 0;
    // Each instance of the loop
    for (int i = 0; i < N; ++i) begin
      eg = N'(1) << i;
      vg = 0;
      #1 `checkh(ug.d, 1'b0);
    end
    eg = 0;
    // Each instance of Mid in each instance of H
    for (int i = 0; i < 4; ++i) begin
      eh = 4'b0001 << i;
      vh = 0;
      #1;
      `checkh(hd0, i < 2 ? 1'b0 : 1'b1);
      `checkh(hd1, i < 2 ? 1'b1 : 1'b0);
    end
    eh = 0;
    // Each instance of T
    for (int i = 0; i < 2; ++i) begin
      et = 2'b01 << i;
      vt = 0;
      #1 `checkh(ut.d, 1'b0);
    end
    et = 0;
    // The bits each instance of V drives
    ev = 2'b11;
    hv = 2'b10;
    vv = 4'b1001;
    #1 `checkh(uv.b, 4'b1001);
    ev = 2'b10;
    #1 `checkh(uv.b, 4'b1000);
    ev = 2'b01;
    hv = 2'b01;
    #1 `checkh(uv.b, 4'b0100);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
