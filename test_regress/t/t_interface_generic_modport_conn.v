// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A generic interface port takes the modport its connection names (IEEE 1800-2023 25.5)

interface ifc;
  int a;
  int b;
  modport ren(input .a(b));
  modport add(input .v(b));
  modport m1(input .w(a));
  modport m2(input .w(b));
  modport wr(output .a(b));
  modport sw(input .a(b), .b(a));
  modport swo(output .a(b), .b(a));
endinterface

interface pifc #(
    parameter type T = logic [6:0]
);
  T a;
  T b;
  modport mp(input .a(b));
endinterface

module rd_a (
    interface p,
    output int o
);
  assign o = p.a;
endmodule

module rd_v (
    interface p,
    output int o
);
  assign o = p.v;
endmodule

module rd_w (
    interface p,
    output int o
);
  assign o = p.w;
endmodule

module wr_a (
    interface p,
    input int v
);
  assign p.a = v;
endmodule

module rd_ab (
    interface p,
    output int o
);
  assign o = 100 * p.a + p.b;
endmodule

module wr_ab (
    interface p,
    input int v
);
  assign p.a = v;
  assign p.b = v + 5;
endmodule

// A type of the interface of a generic interface port
module rd_t (
    interface.mp p,
    output int o
);
  typedef p.T ty_t;
  ty_t data;
  assign data = p.a;
  assign o = int'(data);
endmodule

module rd_t2 (
    interface p,
    output int o
);
  typedef p.T ty_t;
  ty_t data;
  assign data = p.a;
  assign o = int'(data);
endmodule

module fwd_t (
    pifc q,
    output int o1,
    output int o2,
    output int o3
);
  rd_t u1 (
      .p(q),
      .o(o1)
  );
  rd_t u2 (
      .p(q.mp),
      .o(o2)
  );
  rd_t2 u3 (
      .p(q.mp),
      .o(o3)
  );
endmodule

// A generic interface port naming its own modport, connected with and without it
module rd_ren (
    interface.ren p,
    output int o
);
  assign o = p.a;
endmodule

module holder;
  ifc i ();
endmodule

// A modport only the connection names, where another or none is expected, is dropped (as by
// other simulators)
module vif_none (
    interface p,
    output int o
);
  virtual ifc v;
  initial begin
    // verilator lint_off NONSTD
    v = p;
    // verilator lint_on NONSTD
    #2;
    o = v.a;
  end
endmodule

module vif_other (
    interface p,
    output int o
);
  virtual ifc.m1 v;
  initial begin
    // verilator lint_off NONSTD
    v = p;
    // verilator lint_on NONSTD
    #2;
    o = v.w;
  end
endmodule

module rd_m1 (
    ifc.m1 r,
    output int o
);
  assign o = r.w;
endmodule

// Where the modport only the connection names does not allow it
interface ifcs;
  int v = 4;
endinterface

interface ifcu;
  parameter int N = 5;
  localparam int L = 6;
  logic clk = 0;
  int a;
  int b;
  int d = 7;
  ifcs s ();
  if (1) begin : g
    int gv = 9;
  end
  clocking cb @(posedge clk);
    input d;
  endclocking
  function automatic int get();
    return b + 1;
  endfunction
  modport in_a(input a);
endinterface

module unlisted (
    interface p,
    input int v,
    output int o,
    output int o_par,
    output int o_gen,
    output int o_clk,
    output int o_sub
);
  assign o_par = p.N * 10 + p.L;
  assign o_sub = p.s.v;
  // verilator lint_off NONSTD
  assign p.a = v;
  assign p.b = v + 1;
  assign o = p.b + p.get();
  assign o_gen = p.g.gv;
  always @(p.cb) o_clk = p.cb.d;
  // verilator lint_on NONSTD
endmodule

// A net written through an input port, and a modport expression port naming the item of its
// own name written
interface ifcn;
  wire w;
  int c = 1;
  modport m(input w, input .c(c));
endinterface

module drv_one (
    output wire o
);
  assign o = 1'b1;
endmodule

module wr_inputs (
    interface p
);
  // verilator lint_off NONSTD
  drv_one u_drv (.o(p.w));
  initial #1 p.c = 5;
  // verilator lint_on NONSTD
endmodule

module fwd_other (
    interface q,
    output int o
);
  // verilator lint_off NONSTD
  rd_m1 u (
      .r(q),
      .o(o)
  );
  // verilator lint_on NONSTD
endmodule

// Through an interface port of the module making the connection, to a port naming its own
// modport, with and without it
module fwd_own (
    ifc q,
    output int o1,
    output int o2
);
  rd_ren u1 (
      .p(q),
      .o(o1)
  );
  rd_ren u2 (
      .p(q.ren),
      .o(o2)
  );
endmodule

// Through an interface port naming a modport of the module making the connection
module fwd_own_hdr (
    ifc.ren q,
    output int o1,
    output int o2
);
  rd_ren u1 (
      .p(q),
      .o(o1)
  );
  // A connection naming no modport gives the port none, also of a port naming one
  rd_a u2 (
      .p(q),
      .o(o2)
  );
endmodule

// Through an interface port of the module making the connection
module fwd (
    ifc q,
    output int o
);
  rd_a u (
      .p(q.ren),
      .o(o)
  );
endmodule

module t;
  ifc i ();
  int o_ren, o_add, o_m1, o_m2;
  rd_a u_ren (
      .p(i.ren),
      .o(o_ren)
  );
  rd_v u_add (
      .p(i.add),
      .o(o_add)
  );
  rd_w u_m1 (
      .p(i.m1),
      .o(o_m1)
  );
  rd_w u_m2 (
      .p(i.m2),
      .o(o_m2)
  );
  initial begin
    for (int n = 1; n < 4; ++n) begin
      i.a = n * 3;
      i.b = n * 5;
      #1;
      `checkd(o_ren, n * 5);
      `checkd(o_add, n * 5);
      `checkd(o_m1, n * 3);
      `checkd(o_m2, n * 5);
    end
  end

  holder h ();
  int o_hier;
  rd_a u_hier (
      .p(t.h.i.ren),
      .o(o_hier)
  );
  initial begin
    for (int n = 1; n < 4; ++n) begin
      h.i.a = n * 7;
      h.i.b = n * 11;
      #1;
      `checkd(o_hier, n * 11);
    end
  end

  ifc ia[2] ();
  int o_arr;
  rd_a u_arr (
      .p(ia[1].ren),
      .o(o_arr)
  );
  initial begin
    for (int n = 1; n < 4; ++n) begin
      ia[1].a = n * 13;
      ia[1].b = n * 17;
      #1;
      `checkd(o_arr, n * 17);
    end
  end

  ifc iq ();
  int o_fwd;
  fwd u_fwd (
      .q(iq),
      .o(o_fwd)
  );
  initial begin
    for (int n = 1; n < 4; ++n) begin
      iq.a = n * 19;
      iq.b = n * 23;
      #1;
      `checkd(o_fwd, n * 23);
    end
  end

  ifc iw ();
  int v_wr = 0;
  wr_a u_wr (
      .p(iw.wr),
      .v(v_wr)
  );
  initial begin
    for (int n = 1; n < 4; ++n) begin
      v_wr = n * 29;
      #1;
      `checkd(iw.b, n * 29);
      `checkd(iw.a, 0);
    end
  end

  ifc io ();
  int o_own1, o_own2;
  rd_ren u_own1 (
      .p(io),
      .o(o_own1)
  );
  rd_ren u_own2 (
      .p(io.ren),
      .o(o_own2)
  );
  ifc ifo ();
  int o_fwd1, o_fwd2;
  fwd_own u_fwd_own (
      .q(ifo),
      .o1(o_fwd1),
      .o2(o_fwd2)
  );
  ifc ih ();
  int o_hdr1, o_hdr2;
  fwd_own_hdr u_fwd_own_hdr (
      .q(ih),
      .o1(o_hdr1),
      .o2(o_hdr2)
  );
  initial begin
    io.b = 77;
    ifo.b = 78;
    ih.a = 1;
    ih.b = 79;
    #1;
    `checkd(o_own1, 77);
    `checkd(o_own2, 77);
    `checkd(o_fwd1, 78);
    `checkd(o_fwd2, 78);
    `checkd(o_hdr1, 79);
    `checkd(o_hdr2, 1);
  end

  // Modport expressions naming items another port of the modport renames
  ifc is ();
  int o_sw;
  rd_ab u_sw (
      .p(is.sw),
      .o(o_sw)
  );
  ifc iso ();
  int v_swo = 0;
  wr_ab u_swo (
      .p(iso.swo),
      .v(v_swo)
  );
  initial begin
    is.a = 13;
    is.b = 31;
    v_swo = 18;
    #1;
    `checkd(o_sw, 3113);
    `checkd(iso.b, 18);
    `checkd(iso.a, 23);
  end

  pifc ip ();
  int o_t1, o_t2, o_t3;
  fwd_t u_fwd_t (
      .q(ip),
      .o1(o_t1),
      .o2(o_t2),
      .o3(o_t3)
  );
  initial begin
    ip.a = 7'd3;
    ip.b = 7'd5;
    #1;
    `checkd(o_t1, 5);
    `checkd(o_t2, 5);
    `checkd(o_t3, 5);
  end

  ifc idrop ();
  ifcn inet ();
  wr_inputs u_wr_inputs (.p(inet.m));
  initial begin
    #2;
    `checkd(inet.w, 1'b1);
    `checkd(inet.c, 5);
  end

  int o_none, o_other, o_fwd_other, o_unlisted, o_par, o_gen, o_clk, o_sub;
  int v_unlisted = 0;
  ifcu iun ();
  unlisted u_unlisted (
      .p(iun.in_a),
      .v(v_unlisted),
      .o(o_unlisted),
      .o_par(o_par),
      .o_gen(o_gen),
      .o_clk(o_clk),
      .o_sub(o_sub)
  );
  vif_none u_vif_none (
      .p(idrop.ren),
      .o(o_none)
  );
  vif_other u_vif_other (
      .p(idrop.ren),
      .o(o_other)
  );
  fwd_other u_fwd_other (
      .q(idrop.ren),
      .o(o_fwd_other)
  );
  initial begin
    #1;
    idrop.a = 83;
    idrop.b = 89;
    #2;
    `checkd(o_none, 83);
    `checkd(o_other, 83);
    `checkd(o_fwd_other, 83);
    v_unlisted = 41;
    #1;
    `checkd(iun.a, 41);
    `checkd(iun.b, 42);
    `checkd(o_unlisted, 42 + 43);
    `checkd(o_par, 56);
    `checkd(o_gen, 9);
    `checkd(o_sub, 4);
    // verilator lint_off NONSTD
    `checkd(u_unlisted.p.b, 42);
    // verilator lint_on NONSTD
    iun.clk = 1;
    #1;
    `checkd(o_clk, 7);
  end

  initial begin
    #5;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
