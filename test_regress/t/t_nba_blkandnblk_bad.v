// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkd(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Variables written by a blocking assignment in an always procedure and by a nonblocking
// assignment, still reported as BLKANDNBLK, as before. The cases are in top-level modules of
// their own.

// ---- bad
// Variables an 'always_ff' writes, by any assignment, also written by another process (IEEE
// 1800-2023 9.2.2.4), or an 'always' with no event control writes, or another blocking write
// overlaps, so reported as BLKANDNBLK, as before

interface ff_ifc_bad;
  logic x;
endinterface

interface other_ifc_bad;
  logic y;
endinterface

class FfDrv_bad;
  virtual ff_ifc_bad vif;
  function void put(logic d);
    vif.x <= d;
  endfunction
endclass

module bad (
    input clk,
    input logic [7:0] a,
    input logic b,
    output logic f,
    output logic g,
    output logic h,
    output logic k,
    output real r,
    output logic [80:0] o
);

  always_ff @(posedge clk) f <= a[1];
  always @(b) f = b;

  // Through a virtual interface, in a function the 'always_ff' calls
  ff_ifc_bad ff_i ();
  FfDrv_bad ff_d;
  initial begin
    ff_d = new;
    ff_d.vif = ff_i;
  end
  always_ff @(posedge clk) ff_d.put(a[2]);
  always @(b) ff_i.x = b;

  // Also written by a nonblocking assignment in another process
  always @(posedge clk) g <= a[3];
  always_ff @(posedge clk) g <= a[4];
  always @(b) g = b;

  // Through a function exported to a context DPI import the 'always_ff' calls
  export "DPI-C" function set_h;
  import "DPI-C" context function void call_set_h(input bit v);
  function void set_h(input bit v);
    h <= v;
  endfunction
  always_ff @(posedge clk) call_set_h(a[5]);
  always @(b) h = b;

  // In a function called by a task the 'always_ff' calls
  function automatic void put_k(logic d);
    k <= d;
  endfunction
  task automatic put_k_task(logic d);
    put_k(d);
  endtask
  always_ff @(posedge clk) put_k_task(a[6]);
  always @(b) k = b;

  // Through a virtual interface selecting another instance than the blocking assignment writes
  other_ifc_bad other_i0 ();
  other_ifc_bad other_i1 ();
  virtual other_ifc_bad other_vif = other_i0;
  always_ff @(posedge clk) other_vif.y <= a[7];
  always @(b) other_i1.y = b;

  // A non-packed variable
  always @(posedge clk) r <= 1.0;
  always_ff @(posedge clk) r <= 2.0;
  always @(b) r = 3.0;

  // A part of an element, also written by an exact overlap with another process's
  // nonblocking assignment
  bit [1:0] cx[2];
  bit cq;
  always @(b) begin
    cx[0][0] = b;
    cq = b;
  end
  always_ff @(posedge clk) cx[0][0] <= a[0];
  always @(posedge clk) cq <= a[1];

  // A part that may overlap what the 'always_ff' writes, at an index not known to be constant
  logic [7:0] px;
  logic pq;
  int pi = 4;
  always @(b) begin
    px[3:0] = {4{b}};
    pq = b;
  end
  always_ff @(posedge clk) px[pi] <= a[0];
  always @(posedge clk) pq <= a[1];

  // A member of an unpacked structure, in the other order
  struct {
    logic [3:0] f;
    logic [3:0] g;
  } cs;
  logic cr;
  always @(b) begin
    cr = b;
    cs.f = {4{b}};
  end
  always_ff @(posedge clk) cs.f <= a[3:0];
  always @(posedge clk) cr <= a[2];

  // In an override of the virtual function the 'always_ff' calls
  logic [7:0] vv;
  class VBase;
    virtual function void put(logic [7:0] d);
    endfunction
  endclass
  class VDrv extends VBase;
    virtual function void put(logic [7:0] d);
      vv <= d;
    endfunction
  endclass
  VBase v_o;
  initial begin
    VDrv v_d;
    v_d = new;
    v_o = v_d;
  end
  always_ff @(posedge clk) v_o.put(a);
  always @(b) vv = {8{b}};

  // In an 'always' with no event control, which runs again whenever it finishes
  logic [7:0] fr;
  always begin
    @(posedge clk);
    fr[3:2] <= a[1:0];
  end
  always @(posedge clk) fr[1:0] <= a[3:2];
  always @(b) fr[3:0] = {4{b}};

  // In a method of a class an 'always' with no event control calls
  logic [7:0] fc;
  class FcDrv;
    static function void put(logic [1:0] d);
      fc[3:2] <= d;
    endfunction
  endclass
  always begin
    @(posedge clk);
    FcDrv::put(a[1:0]);
  end
  always @(posedge clk) fc[1:0] <= a[3:2];
  always @(b) fc[3:0] = {4{b}};

  // In an 'always @*' with a timing control of its own, which runs as an 'always' with no event
  // control
  logic [7:0] st;
  always @* begin
    @(posedge clk);
    st[3:2] <= a[1:0];
  end
  always @(posedge clk) st[1:0] <= a[3:2];
  always @(b) st[3:0] = {4{b}};

  // Written by a blocking assignment in the 'always_ff'
  logic [7:0] fb;
  always_ff @(posedge clk) fb = a;
  always @(negedge clk) fb <= ~a;
  always @(b) fb = {8{b}};

  // Written through an output and a 'ref' argument of tasks the 'always_ff' calls
  logic [7:0] fo;
  logic [7:0] fr2;
  task automatic put_out(output logic [7:0] v, input logic [7:0] val);
    /*verilator no_inline_task*/
    v <= val;
  endtask
  task automatic put_ref(ref logic [7:0] v, input logic [7:0] val);
    /*verilator no_inline_task*/
    v <= val;
  endtask
  always_ff @(posedge clk) put_out(fo, a);
  always_ff @(posedge clk) put_ref(fr2, a);
  always @(negedge clk) fo <= ~a;
  always @(negedge clk) fr2 <= ~a;
  always @(b) fo = {8{b}};
  always @(b) fr2 = {8{b}};

  // Written by a blocking assignment in other clocked logic overlapping what the always
  // procedure writes
  logic [7:0] cw;
  always @(b) cw = {8{b}};
  always @(posedge clk) cw[3:0] = a[3:0];
  always @(negedge clk) cw <= a;

  assign o = {cx[0], cq, cs.f, cr, vv, fr, st, fc, px, pq, fb, fo, fr2, cw};

endmodule

// ---- unsup
interface arr_ifc_unsup;
  logic x;
endinterface

interface vblk_ifc_unsup;
  logic x;
  logic y;
endinterface

interface vblk2_ifc_unsup;
  logic y;
endinterface

interface task_ifc_unsup;
  logic x;
endinterface

interface sel_ifc_unsup;
  logic x;
endinterface

class TaskDrv_unsup;
  virtual task_ifc_unsup vif;
  task put(logic d);
    vif.x <= d;
  endtask
endclass

module unsup (
    input clk,
    input logic [7:0] a,
    input logic b,
    input logic sel,
    output logic [7:0] y,
    output logic v,
    output logic q,
    output logic z
);

  // An 'always @*' blocking write of a variable it also reads, and a nonblocking assignment to
  // that variable
  logic [7:0] tmp;
  always @* begin
    tmp = a + 8'd1;
    y = tmp;
  end
  always @(posedge clk) tmp <= 8'h80;

  // An 'always @*' blocking write, and a nonblocking assignment
  always @* v = ~b;
  always @(posedge clk) v <= a[0];

  // A nonblocking assignment through an element of a virtual interface array selected at run
  // time
  arr_ifc_unsup arr_i[2] ();
  virtual arr_ifc_unsup vifs[2];
  initial begin
    vifs[0] = arr_i[0];
    vifs[1] = arr_i[1];
  end
  always @(posedge clk) vifs[sel].x <= a[3];
  always @(b) arr_i[0].x = b;

  // A blocking write through a virtual interface, and nonblocking assignments
  vblk_ifc_unsup vblk_i ();
  virtual vblk_ifc_unsup vblk_vif = vblk_i;
  always @(b) vblk_vif.y = b;
  always @(posedge clk) vblk_i.y <= a[4];
  always @(posedge clk) vblk_vif.x <= a[5];

  // The same, with also a direct blocking write the procedure makes, of an interface of its own
  vblk2_ifc_unsup vblk2_i ();
  virtual vblk2_ifc_unsup vblk2_vif = vblk2_i;
  always @(b) begin
    vblk2_vif.y = b;
    z = b;
  end
  always @(posedge clk) vblk2_i.y <= a[4];
  always @(posedge clk) z <= a[5];

  // A blocking write of an element, and a nonblocking assignment at a run-time index, which
  // may update it
  logic arr2[2];
  always @(b) arr2[1] = b;
  always @(posedge clk) arr2[sel] <= a[6];

  // A blocking write through a handle, and a nonblocking assignment to the handle
  sel_ifc_unsup sel0_i ();
  sel_ifc_unsup sel1_i ();
  virtual sel_ifc_unsup sel_vif = sel0_i;
  always @(posedge clk) sel_vif <= sel ? sel1_i : sel0_i;
  always @(b) sel_vif.x = b;

  // A nonblocking assignment in a task an 'always_ff' calls, which another process may write
  // (IEEE 1800-2023 9.2.2.2), also when the task is a method writing through a virtual interface
  task automatic put_q(logic d);
    q <= d;
  endtask
  always_ff @(posedge clk) put_q(a[6]);
  always @(b) q = b;
  task_ifc_unsup task_i ();
  TaskDrv_unsup task_d;
  initial begin
    task_d = new;
    task_d.vif = task_i;
  end
  always_ff @(posedge clk) task_d.put(a[7]);
  always @(b) task_i.x = b;

endmodule

// ---- multi
// Variables written by a blocking assignment in an always procedure overlapping what a
// nonblocking assignment updates, and by another blocking assignment, from another procedure,
// to an overlapping part: reported as before, as no procedure writing them is kept from being
// combinational (multi_nba_multi and multi_star_multi are designs on which, with BLKANDNBLK waived, the
// values would differ from those IEEE 1800-2023 gives)

interface ifc_multi;
  logic [1:0] x;
endinterface

interface ifc2_multi;
  logic [1:0] x;
endinterface

module multi (
    input clk,
    input logic [7:0] a,
    input logic [7:0] b,
    input logic [7:0] d,
    output logic [7:0] v,
    output logic [3:0] w,
    output logic [7:0] u
);

  // A second, combinational, writer not overlapping the nonblocking assignment
  always @(a) v = a;
  always @(b) v[7:4] = b[3:0];
  always @(posedge clk) v[0] <= d[0];

  // A second writer also overlapping the nonblocking assignment
  always @(a) w[3:0] = a[3:0];
  always @(b) w[1] = b[1];
  always @(posedge clk) w[1] <= d[1];

  // A second, combinational, writer of parts starting below those of the first
  always @(a) u[7:4] = a[3:0];
  always @(b) u[5:0] = b[5:0];
  always @(posedge clk) u[7] <= d[3];

  // A second, combinational, writer through a virtual interface
  ifc_multi i0 ();
  ifc_multi i1 ();
  virtual ifc_multi vh = i1;
  always @(a) i0.x = a[1:0];
  always @* vh.x[1] = b[2];
  always @(posedge clk) i0.x[0] <= d[2];

  // A combinational writer through a virtual interface of a part another instance updates by
  // a nonblocking assignment, so it is reported for each instance
  ifc2_multi i2 ();
  ifc2_multi i3 ();
  virtual ifc2_multi vh2 = i3;
  always @(a) i2.x[0] = a[3];
  always @(posedge clk) i2.x[0] <= d[4];
  always @(posedge clk) i3.x[1] <= d[5];
  always @* vh2.x[1] = b[4];

  multi_nba_multi u_nba ();
  multi_star_multi u_star ();

endmodule

module multi_nba_multi;
  logic [7:0] v = 8'h00;
  logic [7:0] a = 8'h00;
  logic [7:0] b = 8'h00;

  always @(a) v = a;
  always @(b) v[7:4] = b[3:0];

  initial begin
    #1;
    b = 8'h05;
    #1;
    if (v !== 8'h50) $fatal(1, "step 1: got %h, expected 50", v);
    a = 8'h0f;
    #1;
    if (v !== 8'h0f) $fatal(1, "step 2: got %h, expected 0f", v);
    v[0] <= 1'b0;
    #1;
    if (v !== 8'h0e) $fatal(1, "step 3: got %h, expected 0e", v);
    $info("PASSED");
    $finish;
  end
endmodule

module multi_star_multi;
  logic [7:0] v = 8'h42;
  logic [7:0] h = 8'hf7;
  logic [15:0] b0 = 16'h0b47;
  logic [15:0] b1 = 16'h4edb;
  logic [7:0] x1 = 8'h0c;

  task bt0(input logic [0:0] x);
    v[0] = x ^ h[0];
  endtask
  task automatic bt1(input logic [7:0] x);
    v = x ^ 8'h99;
  endtask
  function automatic void nf50(input logic [0:0] x);
    v[4] <= x ^ 1'b1;
  endfunction
  task automatic nt51(input logic [0:0] x);
    v[5] <= x;
  endtask

  always @(*) bt0(b0[0]);
  always @(x1, b1) bt1(b1[7:0]);

  initial begin
    #1;
    if (v !== 8'h42) $fatal(1, "init: got %h, expected 42", v);
    nf50(1'b0);
    b1 = 16'h6be4;
    nt51(1'b0);
    h = 8'h6d;
    #1;
    if (v !== 8'h5d) $fatal(1, "step 1: got %h, expected 5d", v);
    $info("PASSED");
    $finish;
  end
endmodule

// ---- multi_call
// Generated: blocking writers of 'v' in procedures calling tasks and functions, one an
// 'always @*' (which may re-run when a variable only its callee reads changes), and nonblocking
// writes overlapping some of them: reported as before, as BLKANDNBLK (the values each checks are
// those IEEE 1800-2023 gives, in every order it allows)
module multi_call;
  call_star_multi_call u_star ();
  call_hidden_multi_call u_hidden ();
endmodule

module call_star_multi_call;
  logic [7:0] v = 8'h42;
  logic [7:0] h = 8'hf7;
  logic [0:0] clk = 1'h0;
  logic [15:0] b0 = 16'hb47;
  logic [15:0] b1 = 16'h4edb;
  logic [7:0] x1 = 8'hc;
  task bt0(input logic [0:0] x);
    v[0] = x ^ 1'h0 ^ h[0:0];
  endtask
  task automatic bt1(input logic [7:0] x);
    v = x ^ 8'h99;
  endtask
  function automatic void nf50(input logic [0:0] x);
    v[4] <= x ^ 1'h1;
  endfunction
  task automatic nt51(input logic [0:0] x);
    v[5] <= x ^ 1'h0;
  endtask
  always @(*) bt0(b0[0]);
  always @(x1, b1) bt1(b1[7:0]);
  logic [7:0] rc_0;
  assign rc_0 = v;
  logic [7:0] rb_0;
  always_comb rb_0 = v;
  logic [7:0] lw_0 = 8'h42;
  int wn_0 = 0;
  int sn_0 = 0;
  always @(v) begin
    lw_0 = v;
    wn_0 = wn_0 + 1;
  end
  initial begin
    #1000;
    $fatal(1, "timeout");
  end
  initial begin
    #1;
    if (v !== 8'h42) $fatal(1, "init v: got %b expected %b", v, 8'h42);
    if (rc_0 !== 8'h42) $fatal(1, "init rc_0: got %b expected %b", rc_0, 8'h42);
    if (rb_0 !== 8'h42) $fatal(1, "init rb_0: got %b expected %b", rb_0, 8'h42);
    if (lw_0 !== 8'h42) $fatal(1, "init lw_0: got %b expected %b", lw_0, 8'h42);
    // step 1 (model candidate 2, tags -)
    sn_0 = wn_0;
    #0;
    nf50(1'h0);
    b1 = 16'h6be4;
    nt51(1'h0);
    h = 8'h6d;
    #1;
    if (v !== 8'h5d) $fatal(1, "s1 v: got %b expected %b", v, 8'h5d);
    if (rc_0 !== 8'h5d) $fatal(1, "s1 rc_0: got %b expected %b", rc_0, 8'h5d);
    if (rb_0 !== 8'h5d) $fatal(1, "s1 rb_0: got %b expected %b", rb_0, 8'h5d);
    if (lw_0 !== 8'h5d) $fatal(1, "s1 lw_0: got %b expected %b", lw_0, 8'h5d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s1 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 2 (model candidate 0, tags -)
    sn_0 = wn_0;
    h = 8'h65;
    b1 = 16'hfddb;
    #1;
    if (v !== 8'h42) $fatal(1, "s2 v: got %b expected %b", v, 8'h42);
    if (rc_0 !== 8'h42) $fatal(1, "s2 rc_0: got %b expected %b", rc_0, 8'h42);
    if (rb_0 !== 8'h42) $fatal(1, "s2 rb_0: got %b expected %b", rb_0, 8'h42);
    if (lw_0 !== 8'h42) $fatal(1, "s2 lw_0: got %b expected %b", lw_0, 8'h42);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s2 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 3 (model candidate 0, tags -)
    sn_0 = wn_0;
    b0 = 16'h1293;
    #1;
    if (v !== 8'h42) $fatal(1, "s3 v: got %b expected %b", v, 8'h42);
    if (rc_0 !== 8'h42) $fatal(1, "s3 rc_0: got %b expected %b", rc_0, 8'h42);
    if (rb_0 !== 8'h42) $fatal(1, "s3 rb_0: got %b expected %b", rb_0, 8'h42);
    if (lw_0 !== 8'h42) $fatal(1, "s3 lw_0: got %b expected %b", lw_0, 8'h42);
    if ((wn_0 != sn_0) !== 1'b0) $fatal(1, "s3 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b0);
    // step 4 (model candidate 0, tags -)
    sn_0 = wn_0;
    nt51(1'h1);
    b0 = 16'h3205;
    #1;
    if (v !== 8'h62) $fatal(1, "s4 v: got %b expected %b", v, 8'h62);
    if (rc_0 !== 8'h62) $fatal(1, "s4 rc_0: got %b expected %b", rc_0, 8'h62);
    if (rb_0 !== 8'h62) $fatal(1, "s4 rb_0: got %b expected %b", rb_0, 8'h62);
    if (lw_0 !== 8'h62) $fatal(1, "s4 lw_0: got %b expected %b", lw_0, 8'h62);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s4 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 5 (model candidate 0, tags -)
    sn_0 = wn_0;
    #0;
    b1 = 16'h3a36;
    #1;
    if (v !== 8'haf) $fatal(1, "s5 v: got %b expected %b", v, 8'haf);
    if (rc_0 !== 8'haf) $fatal(1, "s5 rc_0: got %b expected %b", rc_0, 8'haf);
    if (rb_0 !== 8'haf) $fatal(1, "s5 rb_0: got %b expected %b", rb_0, 8'haf);
    if (lw_0 !== 8'haf) $fatal(1, "s5 lw_0: got %b expected %b", lw_0, 8'haf);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s5 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 6 (model candidate 1, tags -)
    sn_0 = wn_0;
    b1 = 16'hfd0c;
    h = 8'ha4;
    #1;
    if (v !== 8'h95) $fatal(1, "s6 v: got %b expected %b", v, 8'h95);
    if (rc_0 !== 8'h95) $fatal(1, "s6 rc_0: got %b expected %b", rc_0, 8'h95);
    if (rb_0 !== 8'h95) $fatal(1, "s6 rb_0: got %b expected %b", rb_0, 8'h95);
    if (lw_0 !== 8'h95) $fatal(1, "s6 lw_0: got %b expected %b", lw_0, 8'h95);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s6 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 7 (model candidate 0, tags -)
    sn_0 = wn_0;
    clk = 1'b1;
    #1;
    if (v !== 8'h95) $fatal(1, "s7 v: got %b expected %b", v, 8'h95);
    if (rc_0 !== 8'h95) $fatal(1, "s7 rc_0: got %b expected %b", rc_0, 8'h95);
    if (rb_0 !== 8'h95) $fatal(1, "s7 rb_0: got %b expected %b", rb_0, 8'h95);
    if (lw_0 !== 8'h95) $fatal(1, "s7 lw_0: got %b expected %b", lw_0, 8'h95);
    if ((wn_0 != sn_0) !== 1'b0) $fatal(1, "s7 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b0);
    $finish;
  end
endmodule

module call_hidden_multi_call;
  logic [7:0] v = 8'h3a;
  logic [7:0] h = 8'he6;
  logic [0:0] clk = 1'h0;
  logic [15:0] b0 = 16'h6a56;
  logic [15:0] b1 = 16'h3c05;
  logic [15:0] p2 = 16'hf3ec;
  logic [15:0] q10 = 16'h8c10;
  logic [0:0] en10 = 1'h1;
  function void bf0(input logic [0:0] x);
    v[6] = x ^ 1'h0 ^ h[0:0];
  endfunction
  task automatic bt1(input logic [1:0] x);
    v[3:2] = x ^ 2'h3;
  endtask
  task automatic bt2(input logic [2:0] x);
    v[7:5] = x ^ 3'h4;
  endtask
  task automatic nt10(input logic [0:0] x);
    v[7] <= x ^ 1'h0;
  endtask
  function automatic void nf50(input logic [0:0] x);
    v[0] <= x ^ 1'h0;
  endfunction
  function void nf51(input logic [0:0] x);
    v[3] <= x ^ 1'h0;
  endfunction
  always @* bf0(b0[0]);
  always @(b1) bt1(b1[1:0]);
  always @(posedge clk) bt2(p2[2:0]);
  always @(posedge clk) if (en10) nt10(q10[0]);
  logic [7:0] rc_0;
  assign rc_0 = v;
  logic [7:0] rb_0;
  always_comb rb_0 = v;
  logic [7:0] lw_0 = 8'h3a;
  int wn_0 = 0;
  int sn_0 = 0;
  always @(v) begin
    lw_0 = v;
    wn_0 = wn_0 + 1;
  end
  initial begin
    #1000;
    $fatal(1, "timeout");
  end
  initial begin
    #1;
    if (v !== 8'h3a) $fatal(1, "init v: got %b expected %b", v, 8'h3a);
    if (rc_0 !== 8'h3a) $fatal(1, "init rc_0: got %b expected %b", rc_0, 8'h3a);
    if (rb_0 !== 8'h3a) $fatal(1, "init rb_0: got %b expected %b", rb_0, 8'h3a);
    if (lw_0 !== 8'h3a) $fatal(1, "init lw_0: got %b expected %b", lw_0, 8'h3a);
    // step 1 (model candidate 2, tags -)
    sn_0 = wn_0;
    h = 8'he;
    q10 = 16'h84ce;
    clk = 1'b1;
    #1;
    if (v !== 8'h1a) $fatal(1, "s1 v: got %b expected %b", v, 8'h1a);
    if (rc_0 !== 8'h1a) $fatal(1, "s1 rc_0: got %b expected %b", rc_0, 8'h1a);
    if (rb_0 !== 8'h1a) $fatal(1, "s1 rb_0: got %b expected %b", rb_0, 8'h1a);
    if (lw_0 !== 8'h1a) $fatal(1, "s1 lw_0: got %b expected %b", lw_0, 8'h1a);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s1 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 2 (model candidate 0, tags -)
    sn_0 = wn_0;
    en10 = 1'h1;
    q10 = 16'hfa4d;
    #1;
    if (v !== 8'h1a) $fatal(1, "s2 v: got %b expected %b", v, 8'h1a);
    if (rc_0 !== 8'h1a) $fatal(1, "s2 rc_0: got %b expected %b", rc_0, 8'h1a);
    if (rb_0 !== 8'h1a) $fatal(1, "s2 rb_0: got %b expected %b", rb_0, 8'h1a);
    if (lw_0 !== 8'h1a) $fatal(1, "s2 lw_0: got %b expected %b", lw_0, 8'h1a);
    if ((wn_0 != sn_0) !== 1'b0) $fatal(1, "s2 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b0);
    // step 3 (model candidate 0, tags -)
    sn_0 = wn_0;
    p2 = 16'hc91a;
    h = 8'h19;
    b1 = 16'hb278;
    clk = 1'b0;
    #0;
    #1;
    if (v !== 8'h1e) $fatal(1, "s3 v: got %b expected %b", v, 8'h1e);
    if (rc_0 !== 8'h1e) $fatal(1, "s3 rc_0: got %b expected %b", rc_0, 8'h1e);
    if (rb_0 !== 8'h1e) $fatal(1, "s3 rb_0: got %b expected %b", rb_0, 8'h1e);
    if (lw_0 !== 8'h1e) $fatal(1, "s3 lw_0: got %b expected %b", lw_0, 8'h1e);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s3 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 4 (model candidate 0, tags -)
    sn_0 = wn_0;
    h = 8'h67;
    p2 = 16'h5fd5;
    clk <= 1'b1;
    #1;
    if (v !== 8'hbe) $fatal(1, "s4 v: got %b expected %b", v, 8'hbe);
    if (rc_0 !== 8'hbe) $fatal(1, "s4 rc_0: got %b expected %b", rc_0, 8'hbe);
    if (rb_0 !== 8'hbe) $fatal(1, "s4 rb_0: got %b expected %b", rb_0, 8'hbe);
    if (lw_0 !== 8'hbe) $fatal(1, "s4 lw_0: got %b expected %b", lw_0, 8'hbe);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s4 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 5 (model candidate 0, tags -)
    sn_0 = wn_0;
    b1 = 16'h9125;
    clk = 1'b0;
    p2 = 16'h2737;
    #1;
    if (v !== 8'hba) $fatal(1, "s5 v: got %b expected %b", v, 8'hba);
    if (rc_0 !== 8'hba) $fatal(1, "s5 rc_0: got %b expected %b", rc_0, 8'hba);
    if (rb_0 !== 8'hba) $fatal(1, "s5 rb_0: got %b expected %b", rb_0, 8'hba);
    if (lw_0 !== 8'hba) $fatal(1, "s5 lw_0: got %b expected %b", lw_0, 8'hba);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s5 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 6 (model candidate 0, tags -)
    sn_0 = wn_0;
    nf51(1'h0);
    #1;
    if (v !== 8'hb2) $fatal(1, "s6 v: got %b expected %b", v, 8'hb2);
    if (rc_0 !== 8'hb2) $fatal(1, "s6 rc_0: got %b expected %b", rc_0, 8'hb2);
    if (rb_0 !== 8'hb2) $fatal(1, "s6 rb_0: got %b expected %b", rb_0, 8'hb2);
    if (lw_0 !== 8'hb2) $fatal(1, "s6 lw_0: got %b expected %b", lw_0, 8'hb2);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s6 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 7 (model candidate 1, tags -)
    sn_0 = wn_0;
    h = 8'h13;
    nf50(1'h0);
    b0 = 16'hdc25;
    en10 = 1'h0;
    p2 = 16'h6954;
    #1;
    if (v !== 8'hb2) $fatal(1, "s7 v: got %b expected %b", v, 8'hb2);
    if (rc_0 !== 8'hb2) $fatal(1, "s7 rc_0: got %b expected %b", rc_0, 8'hb2);
    if (rb_0 !== 8'hb2) $fatal(1, "s7 rb_0: got %b expected %b", rb_0, 8'hb2);
    if (lw_0 !== 8'hb2) $fatal(1, "s7 lw_0: got %b expected %b", lw_0, 8'hb2);
    if ((wn_0 != sn_0) !== 1'b0) $fatal(1, "s7 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b0);
    // step 8 (model candidate 0, tags -)
    sn_0 = wn_0;
    b0 = 16'he798;
    q10 = 16'hd57b;
    nf51(1'h1);
    h = 8'h19;
    #0;
    clk = 1'b1;
    #1;
    if (v !== 8'h1a) $fatal(1, "s8 v: got %b expected %b", v, 8'h1a);
    if (rc_0 !== 8'h1a) $fatal(1, "s8 rc_0: got %b expected %b", rc_0, 8'h1a);
    if (rb_0 !== 8'h1a) $fatal(1, "s8 rb_0: got %b expected %b", rb_0, 8'h1a);
    if (lw_0 !== 8'h1a) $fatal(1, "s8 lw_0: got %b expected %b", lw_0, 8'h1a);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s8 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 9 (model candidate 1, tags -)
    sn_0 = wn_0;
    h = 8'he6;
    q10 = 16'habc1;
    clk = 1'b0;
    #1;
    if (v !== 8'h1a) $fatal(1, "s9 v: got %b expected %b", v, 8'h1a);
    if (rc_0 !== 8'h1a) $fatal(1, "s9 rc_0: got %b expected %b", rc_0, 8'h1a);
    if (rb_0 !== 8'h1a) $fatal(1, "s9 rb_0: got %b expected %b", rb_0, 8'h1a);
    if (lw_0 !== 8'h1a) $fatal(1, "s9 lw_0: got %b expected %b", lw_0, 8'h1a);
    if ((wn_0 != sn_0) !== 1'b0) $fatal(1, "s9 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b0);
    // step 10 (model candidate 0, tags -)
    sn_0 = wn_0;
    en10 = 1'h0;
    nf50(1'h1);
    p2 = 16'h96fe;
    #1;
    if (v !== 8'h1b) $fatal(1, "s10 v: got %b expected %b", v, 8'h1b);
    if (rc_0 !== 8'h1b) $fatal(1, "s10 rc_0: got %b expected %b", rc_0, 8'h1b);
    if (rb_0 !== 8'h1b) $fatal(1, "s10 rb_0: got %b expected %b", rb_0, 8'h1b);
    if (lw_0 !== 8'h1b) $fatal(1, "s10 lw_0: got %b expected %b", lw_0, 8'h1b);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s10 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 11 (model candidate 0, tags -)
    sn_0 = wn_0;
    p2 = 16'h5254;
    nf51(1'h0);
    h = 8'he4;
    nf50(1'h1);
    en10 = 1'h0;
    #1;
    if (v !== 8'h13) $fatal(1, "s11 v: got %b expected %b", v, 8'h13);
    if (rc_0 !== 8'h13) $fatal(1, "s11 rc_0: got %b expected %b", rc_0, 8'h13);
    if (rb_0 !== 8'h13) $fatal(1, "s11 rb_0: got %b expected %b", rb_0, 8'h13);
    if (lw_0 !== 8'h13) $fatal(1, "s11 lw_0: got %b expected %b", lw_0, 8'h13);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s11 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    $finish;
  end
endmodule

// ---- multi_gen
// Generated: two blocking writers of overlapping bits of 'v' in different procedures, and
// nonblocking writes overlapping only one of them: reported as before, as BLKANDNBLK (the
// values each checks are those IEEE 1800-2023 gives, in every order it allows)
module multi_gen;
  gen_disjoint32_multi_gen u_disjoint32 ();
  gen_star8_multi_gen u_star8 ();
endmodule

module gen_disjoint32_multi_gen;
  logic [31:0] v = 32'h70b7c13d;
  logic [0:0] clk = 1'h0;
  logic [31:0] b0 = 32'h4737bc6b;
  logic [31:0] b1 = 32'h6815e1e4;
  logic [7:0] x1 = 8'h4f;
  always @(b0) begin
    v[10:8] = (b0[2:0] ^ 3'h2);
    v[31:11] = (b0[20:0] ^ 21'h19aa93);
  end
  always @(x1 or b1) v[31:24] = (b1[7:0] ^ 8'h94);
  logic [31:0] rc_0;
  assign rc_0 = v;
  logic [31:0] rb_0;
  always_comb rb_0 = v;
  logic [31:0] lw_0 = 32'h70b7c13d;
  int wn_0 = 0;
  int sn_0 = 0;
  always @(v) begin
    lw_0 = v;
    wn_0 = wn_0 + 1;
  end
  initial begin
    #1000;
    $fatal(1, "timeout");
  end
  initial begin
    #1;
    if (v !== 32'h70b7c13d) $fatal(1, "init v: got %b expected %b", v, 32'h70b7c13d);
    if (rc_0 !== 32'h70b7c13d) $fatal(1, "init rc_0: got %b expected %b", rc_0, 32'h70b7c13d);
    if (rb_0 !== 32'h70b7c13d) $fatal(1, "init rb_0: got %b expected %b", rb_0, 32'h70b7c13d);
    if (lw_0 !== 32'h70b7c13d) $fatal(1, "init lw_0: got %b expected %b", lw_0, 32'h70b7c13d);
    // step 1 (model candidate 0, tags -)
    sn_0 = wn_0;
    b0 <= 32'hb4766dc5;
    b1 = 32'h3e77d635;
    b0 = 32'h97cea3fd;
    clk = 1'b1;
    #1;
    if (v !== 32'h7e3ab73d) $fatal(1, "s1 v: got %b expected %b", v, 32'h7e3ab73d);
    if (rc_0 !== 32'h7e3ab73d) $fatal(1, "s1 rc_0: got %b expected %b", rc_0, 32'h7e3ab73d);
    if (rb_0 !== 32'h7e3ab73d) $fatal(1, "s1 rb_0: got %b expected %b", rb_0, 32'h7e3ab73d);
    if (lw_0 !== 32'h7e3ab73d) $fatal(1, "s1 lw_0: got %b expected %b", lw_0, 32'h7e3ab73d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s1 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 2 (model candidate 0, tags -)
    sn_0 = wn_0;
    b0 = 32'h9dc65705;
    clk = 1'b0;
    b1 = 32'h3e77d635;
    #1;
    if (v !== 32'hffecb73d) $fatal(1, "s2 v: got %b expected %b", v, 32'hffecb73d);
    if (rc_0 !== 32'hffecb73d) $fatal(1, "s2 rc_0: got %b expected %b", rc_0, 32'hffecb73d);
    if (rb_0 !== 32'hffecb73d) $fatal(1, "s2 rb_0: got %b expected %b", rb_0, 32'hffecb73d);
    if (lw_0 !== 32'hffecb73d) $fatal(1, "s2 lw_0: got %b expected %b", lw_0, 32'hffecb73d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s2 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 3 (model candidate 0, tags -)
    sn_0 = wn_0;
    b1 <= 32'hc9711624;
    x1 = 8'h2c;
    b1 = 32'h3e77d635;
    clk = 1'b1;
    b0 = 32'h5088ebd5;
    #1;
    if (v !== 32'hb00a373d) $fatal(1, "s3 v: got %b expected %b", v, 32'hb00a373d);
    if (rc_0 !== 32'hb00a373d) $fatal(1, "s3 rc_0: got %b expected %b", rc_0, 32'hb00a373d);
    if (rb_0 !== 32'hb00a373d) $fatal(1, "s3 rb_0: got %b expected %b", rb_0, 32'hb00a373d);
    if (lw_0 !== 32'hb00a373d) $fatal(1, "s3 lw_0: got %b expected %b", lw_0, 32'hb00a373d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s3 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 4 (model candidate 0, tags -)
    sn_0 = wn_0;
    v[20] <= 1'h0;
    b0 = 32'h5088ebd5;
    b0 <= 32'hd496e28f;
    clk = 1'b0;
    #1;
    if (v !== 32'h7a40e53d) $fatal(1, "s4 v: got %b expected %b", v, 32'h7a40e53d);
    if (rc_0 !== 32'h7a40e53d) $fatal(1, "s4 rc_0: got %b expected %b", rc_0, 32'h7a40e53d);
    if (rb_0 !== 32'h7a40e53d) $fatal(1, "s4 rb_0: got %b expected %b", rb_0, 32'h7a40e53d);
    if (lw_0 !== 32'h7a40e53d) $fatal(1, "s4 lw_0: got %b expected %b", lw_0, 32'h7a40e53d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s4 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 5 (model candidate 1, tags -)
    sn_0 = wn_0;
    b0 = 32'h6d922563;
    b1 = 32'hd08bd347;
    b1 <= 32'hfe1ff4ae;
    #0;
    #1;
    if (v !== 32'h3a7f813d) $fatal(1, "s5 v: got %b expected %b", v, 32'h3a7f813d);
    if (rc_0 !== 32'h3a7f813d) $fatal(1, "s5 rc_0: got %b expected %b", rc_0, 32'h3a7f813d);
    if (rb_0 !== 32'h3a7f813d) $fatal(1, "s5 rb_0: got %b expected %b", rb_0, 32'h3a7f813d);
    if (lw_0 !== 32'h3a7f813d) $fatal(1, "s5 lw_0: got %b expected %b", lw_0, 32'h3a7f813d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s5 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 6 (model candidate 0, tags D1)
    sn_0 = wn_0;
    b0 <= 32'h1824b370;
    b0 = 32'hccef9a01;
    v[19:15] <= 5'h7;
    #0;
    b1 = 32'h932c8fdb;
    #1;
    if (v !== 32'he8cf1a3d) $fatal(1, "s6 v: got %b expected %b", v, 32'he8cf1a3d);
    if (rc_0 !== 32'he8cf1a3d) $fatal(1, "s6 rc_0: got %b expected %b", rc_0, 32'he8cf1a3d);
    if (rb_0 !== 32'he8cf1a3d) $fatal(1, "s6 rb_0: got %b expected %b", rb_0, 32'he8cf1a3d);
    if (lw_0 !== 32'he8cf1a3d) $fatal(1, "s6 lw_0: got %b expected %b", lw_0, 32'he8cf1a3d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s6 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 7 (model candidate 2, tags -)
    sn_0 = wn_0;
    b0 = 32'h64b2f78f;
    clk = 1'b1;
    #1;
    if (v !== 32'h5ae8e53d) $fatal(1, "s7 v: got %b expected %b", v, 32'h5ae8e53d);
    if (rc_0 !== 32'h5ae8e53d) $fatal(1, "s7 rc_0: got %b expected %b", rc_0, 32'h5ae8e53d);
    if (rb_0 !== 32'h5ae8e53d) $fatal(1, "s7 rb_0: got %b expected %b", rb_0, 32'h5ae8e53d);
    if (lw_0 !== 32'h5ae8e53d) $fatal(1, "s7 lw_0: got %b expected %b", lw_0, 32'h5ae8e53d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s7 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 8 (model candidate 1, tags -)
    sn_0 = wn_0;
    b0 = 32'he962091f;
    x1 = 8'h62;
    b1 <= 32'h1d22e9f7;
    b1 = 32'hb4537f87;
    #1;
    if (v !== 32'h631c653d) $fatal(1, "s8 v: got %b expected %b", v, 32'h631c653d);
    if (rc_0 !== 32'h631c653d) $fatal(1, "s8 rc_0: got %b expected %b", rc_0, 32'h631c653d);
    if (rb_0 !== 32'h631c653d) $fatal(1, "s8 rb_0: got %b expected %b", rb_0, 32'h631c653d);
    if (lw_0 !== 32'h631c653d) $fatal(1, "s8 lw_0: got %b expected %b", lw_0, 32'h631c653d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s8 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    $finish;
  end
endmodule

module gen_star8_multi_gen;
  logic [7:0] v = 8'hc3;
  logic [0:0] clk = 1'h0;
  logic [15:0] b0 = 16'h6019;
  logic [15:0] b1 = 16'h821b;
  always @(b0) begin
    v[1:0] = (b0[1:0] ^ 2'h2);
    v[7:2] = (b0[5:0] ^ 6'h29);
  end
  always @(*) v[7:2] = (b1[5:0] ^ 6'h2b);
  logic [7:0] rc_0;
  assign rc_0 = v;
  logic [7:0] rb_0;
  always_comb rb_0 = v;
  logic [7:0] lw_0 = 8'hc3;
  int wn_0 = 0;
  int sn_0 = 0;
  always @(v) begin
    lw_0 = v;
    wn_0 = wn_0 + 1;
  end
  initial begin
    #1000;
    $fatal(1, "timeout");
  end
  initial begin
    #1;
    if (v !== 8'hc3) $fatal(1, "init v: got %b expected %b", v, 8'hc3);
    if (rc_0 !== 8'hc3) $fatal(1, "init rc_0: got %b expected %b", rc_0, 8'hc3);
    if (rb_0 !== 8'hc3) $fatal(1, "init rb_0: got %b expected %b", rb_0, 8'hc3);
    if (lw_0 !== 8'hc3) $fatal(1, "init lw_0: got %b expected %b", lw_0, 8'hc3);
    // step 1 (model candidate 1, tags -)
    sn_0 = wn_0;
    v[1] <= 1'h1;
    v[1] <= 1'h0;
    b1 = 16'h2d5d;
    #1;
    if (v !== 8'hd9) $fatal(1, "s1 v: got %b expected %b", v, 8'hd9);
    if (rc_0 !== 8'hd9) $fatal(1, "s1 rc_0: got %b expected %b", rc_0, 8'hd9);
    if (rb_0 !== 8'hd9) $fatal(1, "s1 rb_0: got %b expected %b", rb_0, 8'hd9);
    if (lw_0 !== 8'hd9) $fatal(1, "s1 lw_0: got %b expected %b", lw_0, 8'hd9);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s1 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 2 (model candidate 1, tags -)
    sn_0 = wn_0;
    v[1] <= 1'h0;
    b1 = 16'hdf50;
    #0;
    clk = 1'b1;
    #1;
    if (v !== 8'hed) $fatal(1, "s2 v: got %b expected %b", v, 8'hed);
    if (rc_0 !== 8'hed) $fatal(1, "s2 rc_0: got %b expected %b", rc_0, 8'hed);
    if (rb_0 !== 8'hed) $fatal(1, "s2 rb_0: got %b expected %b", rb_0, 8'hed);
    if (lw_0 !== 8'hed) $fatal(1, "s2 lw_0: got %b expected %b", lw_0, 8'hed);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s2 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 3 (model candidate 0, tags -)
    sn_0 = wn_0;
    clk = 1'b0;
    b1 <= 16'hdfd5;
    b1 = 16'h4270;
    #1;
    if (v !== 8'hf9) $fatal(1, "s3 v: got %b expected %b", v, 8'hf9);
    if (rc_0 !== 8'hf9) $fatal(1, "s3 rc_0: got %b expected %b", rc_0, 8'hf9);
    if (rb_0 !== 8'hf9) $fatal(1, "s3 rb_0: got %b expected %b", rb_0, 8'hf9);
    if (lw_0 !== 8'hf9) $fatal(1, "s3 lw_0: got %b expected %b", lw_0, 8'hf9);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s3 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 4 (model candidate 0, tags -)
    sn_0 = wn_0;
    v[1] <= 1'h1;
    v[0] <= 1'h1;
    b1 = 16'hdf30;
    clk = 1'b1;
    #1;
    if (v !== 8'h6f) $fatal(1, "s4 v: got %b expected %b", v, 8'h6f);
    if (rc_0 !== 8'h6f) $fatal(1, "s4 rc_0: got %b expected %b", rc_0, 8'h6f);
    if (rb_0 !== 8'h6f) $fatal(1, "s4 rb_0: got %b expected %b", rb_0, 8'h6f);
    if (lw_0 !== 8'h6f) $fatal(1, "s4 lw_0: got %b expected %b", lw_0, 8'h6f);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s4 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 5 (model candidate 1, tags -)
    sn_0 = wn_0;
    clk = 1'b0;
    v[1] <= 1'h0;
    b1 <= 16'h11d4;
    b1 = 16'h2df0;
    b0 = 16'h5605;
    v[1:0] <= 2'h0;
    #0;
    #1;
    if (v !== 8'hfc) $fatal(1, "s5 v: got %b expected %b", v, 8'hfc);
    if (rc_0 !== 8'hfc) $fatal(1, "s5 rc_0: got %b expected %b", rc_0, 8'hfc);
    if (rb_0 !== 8'hfc) $fatal(1, "s5 rb_0: got %b expected %b", rb_0, 8'hfc);
    if (lw_0 !== 8'hfc) $fatal(1, "s5 lw_0: got %b expected %b", lw_0, 8'hfc);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s5 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 6 (model candidate 0, tags -)
    sn_0 = wn_0;
    b0 <= 16'hf037;
    clk = 1'b1;
    #1;
    if (v !== 8'h79) $fatal(1, "s6 v: got %b expected %b", v, 8'h79);
    if (rc_0 !== 8'h79) $fatal(1, "s6 rc_0: got %b expected %b", rc_0, 8'h79);
    if (rb_0 !== 8'h79) $fatal(1, "s6 rb_0: got %b expected %b", rb_0, 8'h79);
    if (lw_0 !== 8'h79) $fatal(1, "s6 lw_0: got %b expected %b", lw_0, 8'h79);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s6 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 7 (model candidate 1, tags -)
    sn_0 = wn_0;
    b1 = 16'h2d1b;
    clk = 1'b0;
    #1;
    if (v !== 8'hc1) $fatal(1, "s7 v: got %b expected %b", v, 8'hc1);
    if (rc_0 !== 8'hc1) $fatal(1, "s7 rc_0: got %b expected %b", rc_0, 8'hc1);
    if (rb_0 !== 8'hc1) $fatal(1, "s7 rb_0: got %b expected %b", rb_0, 8'hc1);
    if (lw_0 !== 8'hc1) $fatal(1, "s7 lw_0: got %b expected %b", lw_0, 8'hc1);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s7 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 8 (model candidate 1, tags -)
    sn_0 = wn_0;
    b0 = 16'hd2d;
    b1 <= 16'hcb27;
    b1 = 16'hde21;
    clk = 1'b1;
    #1;
    if (v !== 8'h33) $fatal(1, "s8 v: got %b expected %b", v, 8'h33);
    if (rc_0 !== 8'h33) $fatal(1, "s8 rc_0: got %b expected %b", rc_0, 8'h33);
    if (rb_0 !== 8'h33) $fatal(1, "s8 rb_0: got %b expected %b", rb_0, 8'h33);
    if (lw_0 !== 8'h33) $fatal(1, "s8 lw_0: got %b expected %b", lw_0, 8'h33);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s8 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 9 (model candidate 0, tags -)
    sn_0 = wn_0;
    b1 = 16'h94e1;
    b1 <= 16'he1c;
    b0 = 16'h8759;
    clk = 1'b0;
    #1;
    if (v !== 8'hdf) $fatal(1, "s9 v: got %b expected %b", v, 8'hdf);
    if (rc_0 !== 8'hdf) $fatal(1, "s9 rc_0: got %b expected %b", rc_0, 8'hdf);
    if (rb_0 !== 8'hdf) $fatal(1, "s9 rb_0: got %b expected %b", rb_0, 8'hdf);
    if (lw_0 !== 8'hdf) $fatal(1, "s9 lw_0: got %b expected %b", lw_0, 8'hdf);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s9 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 10 (model candidate 1, tags -)
    sn_0 = wn_0;
    b1 = 16'h3f0b;
    #0;
    b0 = 16'h6942;
    clk = 1'b1;
    #1;
    if (v !== 8'hac) $fatal(1, "s10 v: got %b expected %b", v, 8'hac);
    if (rc_0 !== 8'hac) $fatal(1, "s10 rc_0: got %b expected %b", rc_0, 8'hac);
    if (rb_0 !== 8'hac) $fatal(1, "s10 rb_0: got %b expected %b", rb_0, 8'hac);
    if (lw_0 !== 8'hac) $fatal(1, "s10 lw_0: got %b expected %b", lw_0, 8'hac);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s10 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 11 (model candidate 0, tags -)
    sn_0 = wn_0;
    b0 = 16'hf5a9;
    #1;
    if (v !== 8'h3) $fatal(1, "s11 v: got %b expected %b", v, 8'h3);
    if (rc_0 !== 8'h3) $fatal(1, "s11 rc_0: got %b expected %b", rc_0, 8'h3);
    if (rb_0 !== 8'h3) $fatal(1, "s11 rb_0: got %b expected %b", rb_0, 8'h3);
    if (lw_0 !== 8'h3) $fatal(1, "s11 lw_0: got %b expected %b", lw_0, 8'h3);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s11 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    $finish;
  end
endmodule

// ---- cb_drive
// A variable a clocking block drives with an output skew, in a process run in the Postponed
// region, which so counts as combinational logic writing it: the always procedure writing it is
// not kept from being combinational, and BLKANDNBLK is reported as before
module cb_drive (
    input logic clk,
    input logic clk2,
    input logic b,
    input logic [7:0] d,
    input logic [7:0] v,
    output logic [7:0] x
);
  clocking cb @(posedge clk);
    output #1 x;
  endclocking
  always @(b) x = {8{b}};
  always @(posedge clk2) x <= d;
  always @(posedge clk) cb.x <= v;
endmodule

// ---- init_timed
// Variables an initial procedure, with or without a timing control, also writes by a blocking
// assignment, overlapping what the always procedure writes: the procedure is not kept from being
// combinational, and BLKANDNBLK is reported as before
module init_timed (
    input logic clk,
    input logic b,
    input logic [7:0] a,
    output logic [7:0] ti,
    output logic [7:0] tp
);
  always @(b) ti = {8{b}};
  initial begin
    @(posedge clk) ti = a;
  end
  always @(negedge clk) ti <= ~a;
  always @(b) tp = {8{b}};
  initial tp = 8'h03;
  always @(negedge clk) tp <= a;
endmodule

// ---- waived
// Variables BLKANDNBLK is still reported for, also when a blocking write in clocked logic overlaps
// a nonblocking update: built with the warning waived, by option or by a configuration file
// matching the statements it names, each case keeps the results it had before.

// ---- rp_waived
// A blocking write in the action of a final deferred assertion, run by a process combinational
// as other logic is, and an always procedure writing the same variable, which so is not kept
// from being combinational: BLKANDNBLK is reported as before, and waiving it keeps the results
// it had before
module rp_waived;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic b = 0;
  logic chk = 1;
  logic [7:0] d = 0;
  logic [7:0] x;
  always @(b) x = {8{b}};
  always @(posedge clk) x <= d;
  function void setx();
    x = 8'h77;
  endfunction
  always_comb
    assert final (chk)
    else setx();
  initial begin
    #10 d = 8'h5a;
    b = 1;
    #1 `checkh(x, 8'hff);
    #9 clk = 1;
    #1 `checkh(x, 8'h5a);
    #9 clk = 0;
    #10 d = 8'h33;
    b = 0;
    clk = 1;
    #1 `checkh(x, 8'h33);
    #9 clk = 0;
    #10 b = 1;
    b = 0;  // A zero-time change of b, which runs the combinational process
    #1 `checkh(x, 8'h00);
    done = 1;
  end
endmodule

// ---- rp_real_waived
// As rp_waived, for a variable not of a packed type
module rp_real_waived;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic b = 0;
  logic chk = 1;
  real r;
  always @(b) r = b ? 1.0 : 0.0;
  always @(posedge clk) r <= 2.5;
  function void setr();
    r = 7.0;
  endfunction
  always_comb
    assert final (chk)
    else setr();
  initial begin
    #10 b = 1;
    #1 if (r != 1.0) $stop;
    #9 clk = 1;
    #1 if (r != 1.0) $stop;  // The combinational process ran again after the update
    done = 1;
  end
endmodule

// ---- ff_waived
// A variable an always_ff updates by a nonblocking assignment, also written by an always
// procedure and by a blocking assignment in clocked logic: BLKANDNBLK is reported as before, and
// waiving it keeps the results it had before
module ff_waived;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic clk2 = 0;
  logic [7:0] a = 0;
  logic [7:0] c = 0;
  logic [7:0] d = 0;
  logic [7:0] x;
  always @(a) x = a;
  always @(posedge clk2) x = c;
  always_ff @(posedge clk) x <= d;
  initial begin
    #1 a = 1;
    #1 `checkh(x, 8'h01);
    c = 8'h22;
    clk2 = 1;
    #1 `checkh(x, 8'h22);
    clk2 = 0;
    #1 d = 8'h33;
    clk = 1;
    #1 `checkh(x, 8'h33);
    clk = 0;
    #1 a = 4;
    c = 8'h55;
    d = 8'h66;
    clk = 1;
    clk2 = 1;
    #1 `checkh(x, 8'h66);
    clk = 0;
    clk2 = 0;
    #1 a = 8'h07;
    #1 `checkh(x, 8'h07);
    done = 1;
  end
endmodule

// ---- noevent_waived
// As ff_waived, the nonblocking assignment in an always procedure with no event control
module noevent_waived;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic clk2 = 0;
  logic [7:0] a = 0;
  logic [7:0] c = 0;
  logic [7:0] d = 0;
  logic [7:0] x;
  always @(a) x = a;
  always @(posedge clk2) x = c;
  always begin
    @(posedge clk);
    x <= d;
  end
  initial begin
    #1 a = 1;
    #1 `checkh(x, 8'h01);
    c = 8'h22;
    clk2 = 1;
    #1 `checkh(x, 8'h22);
    clk2 = 0;
    #1 d = 8'h33;
    clk = 1;
    #1 `checkh(x, 8'h33);
    clk = 0;
    #1 a = 8'h07;
    #1 `checkh(x, 8'h07);
    done = 1;
  end
endmodule

// ---- sens_q
// A procedure sensitive to a queue, whose changes clocked logic cannot detect: it is not
// kept from being combinational, so the report and a waived build are as before
module sens_q_waived;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic [7:0] d = 0;
  logic [7:0] x;
  int q[$];
  always @(q) x = 8'(q.size());
  always @(posedge clk) x <= d;
  initial begin
    #10 d = 8'h5a;
    q.push_back(1);
    q.push_back(2);
    q.push_back(3);
    #1 `checkh(x, 8'h03);
    #9 clk = 1;
    #1 `checkh(x, 8'h5a);
    #9 clk = 0;
    #10 q.pop_back();
    #1 `checkh(x, 8'h02);
    done = 1;
  end
endmodule

// ---- sens_d
// As sens_q, for a dynamic array
module sens_d_waived;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic [7:0] d = 0;
  logic [7:0] x;
  int da[];
  always @(da) x = 8'(da.size());
  always @(posedge clk) x <= d;
  initial begin
    #10 d = 8'h5a;
    da = new[3];
    #1 `checkh(x, 8'h03);
    #9 clk = 1;
    #1 `checkh(x, 8'h5a);
    #9 clk = 0;
    #10 da = new[2];
    #1 `checkh(x, 8'h02);
    done = 1;
  end
endmodule

// ---- sens_a
// As sens_q, for an associative array
module sens_a_waived;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic [7:0] d = 0;
  logic [7:0] x;
  int aa[int];
  always @(aa) x = 8'(aa.num());
  always @(posedge clk) x <= d;
  initial begin
    #10 d = 8'h5a;
    aa[1] = 1;
    aa[5] = 2;
    aa[9] = 3;
    #1 `checkh(x, 8'h03);
    #9 clk = 1;
    #1 `checkh(x, 8'h5a);
    #9 clk = 0;
    #10 aa.delete(5);
    #1 `checkh(x, 8'h02);
    done = 1;
  end
endmodule

// ---- flip_clk
// An array element written by a procedure, by an NBA on the edge that also updates by an NBA
// what the procedure is sensitive to, and at a run-time index by a blocking write in other
// clocked logic: as that may write any element, the procedure is not kept, the blocking write
// is not ordered before the commit, as combinational logic also writes the variable, and the
// report and a waived build are as before
module flip_clk_waived;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic clk2 = 0;
  logic b = 0;
  logic nb = 1;
  int i = 2;
  logic [7:0] d = 0;
  logic [7:0] m[4];
  always @(b) m[2] = {8{b}};
  always @(posedge clk) m[2] <= d;
  always @(posedge clk) b <= nb;
  always @(posedge clk2) m[i] = 8'h77;
  initial begin
    #10 d = 8'h5a;
    b = 1;
    #1 `checkh(m[2], 8'hff);
    #9 clk = 1;
    #1 `checkh(m[2], 8'hff);
    #9 clk = 0;
    nb = 0;
    d = 8'h33;
    #10 clk = 1;
    #1 `checkh(m[2], 8'h00);
    #9 clk = 0;
    nb = 1;
    d = 8'h44;
    #10 clk = 1;
    #1 `checkh(m[2], 8'hff);
    #9 clk = 0;
    #10 clk2 = 1;
    #1 `checkh(m[2], 8'hff);
    done = 1;
  end
endmodule

// ---- flip_ff
// As flip_clk, the run-time index write in an always_ff
module flip_ff_waived;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic clk2 = 0;
  logic b = 0;
  logic nb = 1;
  int i = 2;
  logic [7:0] d = 0;
  logic [7:0] m[4];
  always @(b) m[2] = {8{b}};
  always @(posedge clk) m[2] <= d;
  always @(posedge clk) b <= nb;
  always_ff @(posedge clk2) m[i] = 8'h77;
  initial begin
    #10 d = 8'h5a;
    b = 1;
    #1 `checkh(m[2], 8'hff);
    #9 clk = 1;
    #1 `checkh(m[2], 8'hff);
    #9 clk = 0;
    nb = 0;
    d = 8'h33;
    #10 clk = 1;
    #1 `checkh(m[2], 8'h00);
    #9 clk = 0;
    nb = 1;
    d = 8'h44;
    #10 clk = 1;
    #1 `checkh(m[2], 8'hff);
    #9 clk = 0;
    #10 clk2 = 1;
    #1 `checkh(m[2], 8'hff);
    done = 1;
  end
endmodule

module waived;
  rp_waived u_rp ();
  rp_real_waived u_rp_real ();
  ff_waived u_ff ();
  noevent_waived u_noevent ();
  sens_q_waived u_sens_q ();
  sens_d_waived u_sens_d ();
  sens_a_waived u_sens_a ();
  flip_clk_waived u_flip_clk ();
  flip_ff_waived u_flip_ff ();

  initial begin
    wait (u_rp.done && u_rp_real.done && u_ff.done && u_noevent.done
          && u_sens_q.done && u_sens_d.done && u_sens_a.done && u_flip_clk.done && u_flip_ff.done);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

// ---- reactive
// Variables a process run in the Observed or Reactive region also writes by a blocking
// assignment: the fail action of a concurrent assertion, and a clocking block drive with no
// skew. The procedure is not kept from being combinational, and BLKANDNBLK is reported as before
module reactive (
    input logic clk,
    input logic b,
    input logic a,
    input logic [7:0] d,
    input logic [7:0] v,
    output logic [7:0] ra,
    output logic [7:0] rc
);
  always @(b) ra = {8{b}};
  always @(posedge clk) ra <= d;
  assert property (@(posedge clk) a)
  else ra = 8'h77;
  clocking cb @(posedge clk);
    output rc;
  endclocking
  always @(b) rc = {8{b}};
  always @(posedge clk) rc <= d;
  always @(posedge clk) cb.rc <= v;
endmodule
