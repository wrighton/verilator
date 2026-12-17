// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An interface port naming no modport takes the modport its connection names
// (IEEE 1800-2023 25.5, 25.5.4)

class C;
  int x;
endclass

typedef struct {
  int f;
  int g;
} st_t;

interface ifc;
  int a;
  int b;
  C obj;
  st_t s;
  int f;
  int q[$];
  function automatic int get();
    return a + 1;
  endfunction
  modport ren(input .a(b));
  modport sw(input .a(b), .b(a));
  modport add(input .x(b));
  modport both(input a, b);
  modport wr(output .a(b));
  modport fn(input a, import get);
  modport ob(input obj);
  modport mem(input .x(s), input .y(obj), input .z(q));
endinterface

interface pifc #(
    parameter W = 8
);
  logic [W-1:0] a;
  logic [W-1:0] b;
  modport ren(input .a(b));
endinterface

module rd_a (
    ifc p,
    output int o
);
  assign o = p.a;
endmodule

module rd_ab (
    ifc p,
    output int o
);
  assign o = 100 * p.a + p.b;
endmodule

module rd_x (
    ifc p,
    output int o
);
  assign o = p.x;
endmodule

module wr_a (
    ifc p,
    input int v
);
  assign p.a = v;
endmodule

module call_get (
    ifc p,
    output int o
);
  assign o = p.get();
endmodule

// Writing a member of an object is not writing its handle (IEEE 1800-2023 6.20.6)
module wr_obj (
    ifc p
);
  initial begin
    #1;
    p.obj.x = 9;
  end
endmodule

module wr_obj_hdr (
    ifc.ob p
);
  initial begin
    #1;
    p.obj.x = 8;
  end
endmodule

// Members of a struct and of an object an expression port names
module rd_mem (
    ifc p,
    output int o1,
    output int o2,
    output int o3
);
  initial begin
    #1;
    o1 = p.x.f;
    o2 = p.y.x;
    o3 = p.z.size();
  end
endmodule

module rd_p (
    pifc p,
    output int o
);
  assign o = int'(p.a) + $bits(p.a);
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

// A modport only the connection names, where another or none is expected, is dropped (as by
// other simulators)
module vif_none (
    ifc p,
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
    ifc p,
    output int o
);
  virtual ifc.add v;
  initial begin
    // verilator lint_off NONSTD
    v = p;
    // verilator lint_on NONSTD
    #2;
    o = v.x;
  end
endmodule

module rd_add (
    ifc.add r,
    output int o
);
  assign o = r.x;
endmodule

// A modport expression port hides an interface function of its name
interface ifcf;
  int b = 42;
  function automatic int a();
    return 7;
  endfunction
  modport m(input .a(b));
endinterface

module rd_fn (
    ifcf p,
    output int o
);
  assign o = p.a;
endmodule

// Where the modport only the connection names does not allow it
interface ifcu;
  parameter int N = 5;
  localparam int L = 6;
  logic clk = 0;
  int a;
  int b;
  int d = 7;
  if (1) begin : g
    int gv = 9;
  end
  clocking cb @(posedge clk);
    input d;
  endclocking
  function automatic int get();
    return a + 1;
  endfunction
  modport in_a(input a);
endinterface

module unlisted (
    ifcu p,
    input int v,
    output int o,
    output int o_par,
    output int o_gen,
    output int o_clk
);
  assign o_par = p.N * 10 + p.L;
  // verilator lint_off NONSTD
  assign p.a = v;
  assign p.b = v + 1;
  assign o = p.b + p.get();
  assign o_gen = p.g.gv;
  always @(p.cb) o_clk = p.cb.d;
  // verilator lint_on NONSTD
endmodule

module fwd_other (
    ifc q,
    output int o
);
  // verilator lint_off NONSTD
  rd_add u (
      .r(q),
      .o(o)
  );
  // verilator lint_on NONSTD
endmodule

module t;
  ifc i ();
  int o_ren, o_plain, o_both, o_sw, o_x;
  rd_a u_ren (
      .p(i.ren),
      .o(o_ren)
  );
  rd_a u_plain (
      .p(i),
      .o(o_plain)
  );
  rd_a u_both (
      .p(i.both),
      .o(o_both)
  );
  rd_ab u_sw (
      .p(i.sw),
      .o(o_sw)
  );
  rd_x u_x (
      .p(i.add),
      .o(o_x)
  );
  initial begin
    for (int n = 1; n < 4; ++n) begin
      i.a = n * 3;
      i.b = n * 5;
      #1;
      `checkd(o_ren, n * 5);
      `checkd(o_plain, n * 3);
      `checkd(o_both, n * 3);
      `checkd(o_sw, n * 503);
      `checkd(o_x, n * 5);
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

  ifc ifn ();
  int o_fn;
  call_get u_fn (
      .p(ifn.fn),
      .o(o_fn)
  );
  initial begin
    ifn.a = 41;
    #1;
    `checkd(o_fn, 42);
  end

  ifc io ();
  wr_obj u_obj (.p(io.ob));
  ifc ioh ();
  wr_obj_hdr u_obj_hdr (.p(ioh));
  initial begin
    io.obj = new;
    ioh.obj = new;
    #2;
    `checkd(io.obj.x, 9);
    `checkd(ioh.obj.x, 8);
  end

  ifc im ();
  int o_mem1, o_mem2, o_mem3;
  rd_mem u_mem (
      .p(im.mem),
      .o1(o_mem1),
      .o2(o_mem2),
      .o3(o_mem3)
  );
  initial begin
    im.s.f = 51;
    im.f = 52;
    im.obj = new;
    im.obj.x = 53;
    im.q.push_back(54);
    im.q.push_back(55);
    #2;
    `checkd(o_mem1, 51);
    `checkd(o_mem2, 53);
    `checkd(o_mem3, 2);
  end

  ifc ia[2] ();
  int o_arr;
  rd_a u_arr (
      .p(ia[1].ren),
      .o(o_arr)
  );
  initial begin
    ia[1].a = 13;
    ia[1].b = 17;
    #1;
    `checkd(o_arr, 17);
  end

  ifc iq ();
  int o_fwd;
  fwd u_fwd (
      .q(iq),
      .o(o_fwd)
  );
  initial begin
    iq.a = 19;
    iq.b = 23;
    #1;
    `checkd(o_fwd, 23);
  end

  pifc #(.W(15)) ip15 ();
  pifc ip8 ();
  int o_p15, o_p8;
  rd_p u_p15 (
      .p(ip15.ren),
      .o(o_p15)
  );
  rd_p u_p8 (
      .p(ip8.ren),
      .o(o_p8)
  );
  initial begin
    ip15.a = 1;
    ip15.b = 2;
    ip8.a = 3;
    ip8.b = 4;
    #1;
    `checkd(o_p15, 17);
    `checkd(o_p8, 12);
  end

  ifc idrop ();
  ifcf ifnm ();
  ifcf ifw ();
  int o_fn_m, o_fn_whole;
  rd_fn u_fn_m (
      .p(ifnm.m),
      .o(o_fn_m)
  );
  rd_fn u_fn_whole (
      .p(ifw),
      .o(o_fn_whole)
  );
  initial begin
    #1;
    `checkd(o_fn_m, 42);
    `checkd(o_fn_whole, 7);
  end

  int o_none, o_other, o_fwd_other, o_unlisted, o_par, o_gen, o_clk;
  int v_unlisted = 0;
  ifcu iun ();
  unlisted u_unlisted (
      .p(iun.in_a),
      .v(v_unlisted),
      .o(o_unlisted),
      .o_par(o_par),
      .o_gen(o_gen),
      .o_clk(o_clk)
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
    `checkd(o_other, 89);
    `checkd(o_fwd_other, 89);
    v_unlisted = 41;
    #1;
    `checkd(iun.a, 41);
    `checkd(iun.b, 42);
    `checkd(o_unlisted, 42 + 42);
    `checkd(o_par, 56);
    `checkd(o_gen, 9);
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
