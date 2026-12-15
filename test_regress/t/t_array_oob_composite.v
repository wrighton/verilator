// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A read of an unpacked array element at an out-of-range index gives the default value of the
// element type (IEEE 1800-2023 7.4.6, Table 7-1): X for a 4-state type, 0 for a 2-state one,
// null for a class handle, empty for a queue, and for an unpacked struct the default of each
// member, which is its declaration initializer if it has one (7.2.2). Under Verilator, such an
// X is all ones (--x-assign 1) for a packed element, and zero for a member of an unpacked struct
// element; both are values an X may take.
`ifdef VERILATOR
`define XP '1
`define XU '0
`else
`define XP 'x
`define XU 'x
`endif

class C;
  int v;
  function new(int v);
    this.v = v;
  endfunction
endclass

module t;
  typedef struct packed {
    logic [14:0] x;
    bit [6:0] y;
  } ps4_t;
  typedef struct packed {bit [30:0] x;} ps2_t;
  typedef struct {
    int x;
    logic [6:0] y;
    bit [6:0] z = 7'h2a;
    ps2_t p;
    C h;
    int q[$];
    int f[3];
  } us_t;
  typedef union {
    int a;
    bit [7:0] b;
  } u_t;

  // Packed element types
  int pidx;
  initial begin
    ps4_t pa[5];
    ps2_t pb[3:1];
    bit [2:0][6:0] pk[5];
    foreach (pa[i]) pa[i] = '{x: 15'(i + 1), y: 7'(i + 1)};
    foreach (pb[i]) pb[i] = '{x: 31'(i + 100)};
    foreach (pk[i]) pk[i] = {3{7'(i + 1)}};
    for (pidx = -1; pidx <= 6; ++pidx) begin
      `checkh(pa[pidx], pidx inside {[0 : 4]} ? 22'({15'(pidx + 1), 7'(pidx + 1)}) : 22'(`XP));
      `checkh(pa[pidx].x, pidx inside {[0 : 4]} ? 15'(pidx + 1) : 15'(`XP));
      `checkh(pb[pidx], pidx inside {[1 : 3]} ? 31'(pidx + 100) : 31'h0);
      `checkh(pk[pidx], pidx inside {[0 : 4]} ? {3{7'(pidx + 1)}} : 21'h0);
    end
  end

  // Unpacked struct and union element types, read whole and by member
  int uidx;
  initial begin
    us_t ua[4];
    us_t uw;
    u_t na[2:0];
    foreach (ua[i]) begin
      ua[i].x = i + 10;
      ua[i].y = 7'(i + 20);
      ua[i].z = 7'(i + 30);
      ua[i].p = '{x: 31'(i + 40)};
      ua[i].h = new(i);
      ua[i].q = '{i, i};
      ua[i].f = '{i + 1, i + 1, i + 1};
    end
    foreach (na[i]) na[i].a = i + 50;
    for (uidx = -1; uidx <= 5; ++uidx) begin
      `checkh(ua[uidx].x, uidx inside {[0 : 3]} ? uidx + 10 : 0);
      `checkh(ua[uidx].y, uidx inside {[0 : 3]} ? 7'(uidx + 20) : 7'(`XU));
      `checkh(ua[uidx].z, uidx inside {[0 : 3]} ? 7'(uidx + 30) : 7'h2a);
      `checkh(ua[uidx].p, uidx inside {[0 : 3]} ? 31'(uidx + 40) : 31'h0);
      `checkh(ua[uidx].h == null, !(uidx inside {[0 : 3]}));
      `checkh(ua[uidx].f[1], uidx inside {[0 : 3]} ? uidx + 1 : 0);
      uw = ua[uidx];
      `checkh(uw.x, uidx inside {[0 : 3]} ? uidx + 10 : 0);
      `checkh(uw.z, uidx inside {[0 : 3]} ? 7'(uidx + 30) : 7'h2a);
      `checkh(uw.q.size(), uidx inside {[0 : 3]} ? 2 : 0);
      `checkh(na[uidx].a, uidx inside {[0 : 2]} ? uidx + 50 : 0);
    end
  end

  // Class handle and queue element types, in a module and in a class method
  class H;
    C ca[2:5];
    int qa[3][$];
    function void check(int idx);
      `checkh(ca[idx] == null, !(idx inside {[2 : 5]}));
      if (idx inside {[2 : 5]}) `checkh(ca[idx].v, idx);
      `checkh(qa[idx].size(), idx inside {[0 : 2]} ? 1 : 0);
    endfunction
  endclass
  int cidx;
  initial begin
    C ca[2:5];
    H h;
    h = new;
    foreach (ca[i]) ca[i] = new(i);
    foreach (h.ca[i]) h.ca[i] = new(i);
    foreach (h.qa[i]) h.qa[i] = '{i};
    for (cidx = 0; cidx <= 7; ++cidx) begin
      `checkh(ca[cidx] == null, !(cidx inside {[2 : 5]}));
      if (cidx inside {[2 : 5]}) `checkh(ca[cidx].v, cidx);
      h.check(cidx);
    end
  end

  // An element passed to a 'const ref' argument reads as the element, or the default if the
  // index is out of range
  function automatic int byref_s(const ref us_t s);
    return s.x;
  endfunction
  function automatic int byref_c(const ref C c);
    return c == null ? -1 : c.v;
  endfunction
  function automatic int byref_i(const ref int i);
    return i;
  endfunction
  function automatic int lookup(const ref int sel);
    us_t tbl[3];
    foreach (tbl[i]) tbl[i].x = i + 90;
    return tbl[sel].x;
  endfunction
  int ridx;
  initial begin
    us_t rs[3];
    C rc[3];
    int ri[3];
    int rsel[3];
    foreach (rs[i]) rs[i].x = i + 60;
    foreach (rc[i]) rc[i] = new(i + 70);
    foreach (ri[i]) ri[i] = i + 80;
    rsel = '{2, 0, 7};
    for (ridx = 0; ridx <= 4; ++ridx) begin
      `checkh(byref_s(rs[ridx]), ridx < 3 ? ridx + 60 : 0);
      `checkh(byref_c(rc[ridx]), ridx < 3 ? ridx + 70 : -1);
      `checkh(byref_i(ri[ridx]), ridx < 3 ? ridx + 80 : 0);
      `checkh(lookup(rsel[ridx]), ridx == 0 ? 92 : ridx == 1 ? 90 : ridx == 2 ? 0 : 90);
    end
  end

  // An event control on a member of an element
  int eidx = 1;
  us_t es[3];
  int ecount = 0;
  always @(es[eidx].x) ++ecount;
  initial begin
    #1 es[1].x = 5;
    #1 es[2].x = 6;
    #1 `checkh(ecount, 1);
  end

  initial begin
    #5;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
