// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A ref port is another name for the variable it is connected to, so a write at
// either end must be seen at the other.
module sub (
    input bit clk,
    input int cyc,
    ref int y
);
  always @(posedge clk) begin
    if (cyc == 1) y <= 100;
    else if (cyc == 2) `checkd(y, 100)
    else if (cyc == 4) `checkd(y, 200)  // Written by 't'
  end
endmodule

// A ref port read from a task of the instance.
module subtask (
    ref int z
);
  task static check(int expv);
    `checkd(z, expv)
  endtask
endmodule

// A ref port without a data type is still a variable (IEEE 1800-2023 23.2.2.3).
module subimplicit (
    ref p,
    input bit clk,
    input int cyc,
    ref r
);
  always @(posedge clk) begin
    if (cyc == 1) begin
      p <= 1'b1;
      r <= 1'b1;
    end
  end
endmodule

typedef struct {int x;} sx_t;
typedef struct {int q[$];} sq_t;

// Ref ports of nested dynamic types, declared apart from the variables they are connected to
module subnested (
    ref int r_aq[int][$],
    ref int r_qf[$][3],
    ref sx_t r_sq[$],
    ref int r_aqq[int][$][$],
    ref int r_dq[][$],
    ref sq_t r_as[int]
);
  initial begin
    #1;
    `checkd(r_aq[42][1], 31)
    `checkd(r_qf[0][2], 32)
    `checkd(r_sq[1].x, 33)
    `checkd(r_aqq[1][0][1], 34)
    `checkd(r_dq[0][1], 35)
    `checkd(r_as[5].q[1], 36)
    r_aq[42][1] = 41;
    r_qf[0][2] = 42;
    r_sq[1].x = 43;
    r_aqq[1][0][1] = 44;
    r_dq[0][1] = 45;
    r_as[5].q[1] = 46;
    #2;
    `checkd(r_aq[42][0], 51)  // Written by 't'
    `checkd(r_as[5].q[0], 56)  // Written by 't'
  end
endmodule

// Ref ports connected by hierarchical references
module subhier (
    ref int r_i,
    ref int r_q[$],
    ref int r_aq[int][$]
);
  initial begin
    #1;
    `checkd(r_i, 61)
    `checkd(r_q[1], 62)
    `checkd(r_aq[42][1], 63)
    r_i = 71;
    r_q[1] = 72;
    r_aq[42][1] = 73;
  end
endmodule
module holder;
  int i;
  int q[$];
  int aq[int][$];
endmodule

// A ref port that reads and writes the variable it is connected to
module subrw #(
    parameter int D = 1,
    parameter int ADD = 100
) (
    ref int r
);
  int seen;
  initial begin
    #D;
    seen = r;
    r = r + ADD;
  end
endmodule
module holderx;
  int x;
  begin : blk
    int bx;
  end
endmodule
// Ref ports connected by hierarchical references upward, by module or instance name, to a
// sibling, and through this module's own name
module midhier;
  holderx hm ();
  subrw u_up (.r(t.hu.x));
  subrw u_sib (.r(hs.x));
  subrw u_own (.r(midhier.hm.x));
  subrw u_inst (.r(mh.hm.blk.bx));
endmodule
// A ref port connected to another module's ref port
module subref (
    ref int rr
);
  subrw u_rr (.r(rr));
endmodule
// A ref port connected through an interface port, of a module instantiated twice, and through
// a modport that renames the variable
interface ifc;
  int v;
  int w;
  modport mp(ref .w(v));
endinterface
module subifmp (
    ifc.mp ip
);
  subrw u_mp (.r(ip.w));
endmodule
// A ref port connected through a modport naming an item of a nested interface, beside a
// variable of the same name
interface ifn_inner;
  int x;
endinterface
interface ifn;
  ifn_inner inner ();
  int x;
  modport m(ref .v(inner.x));
endinterface
module subnest (
    ifn.m p
);
  subrw a (.r(p.v));
endmodule
// A ref port of a bounded queue of another bound than the variable's, passed on by reference,
// builds; it is not bound to the variable
module subbq (
    ref int r[$:1]
);
  int f0;
  function automatic int first(ref int x[$:1]);
    // verilator no_inline_task
    return x[0];
  endfunction
  initial begin
    #1;
    f0 = first(r);
  end
endmodule
// Ref ports connected through a modport that swaps the names of two variables
interface ifs;
  int a;
  int b;
  modport m(ref .a(b), .b(a));
endinterface
module subswap (
    ifs.m bus
);
  subrw p (.r(bus.a));
  subrw #(.ADD(1000)) q (.r(bus.b));
endmodule
module subif (
    ifc ip
);
  subrw u_if (.r(ip.v));
endmodule
// Ref ports of packed types of other ranges
module subrange (
    ref logic [7:0] r_off,
    ref logic [7:0] r_rev
);
  initial begin
    #1;
    r_off[0] = 1'b1;
    r_rev[7] = 1'b1;
  end
endmodule

module t;

  bit clk = 0;
  always #5 clk = ~clk;

  int cyc = 0;
  // Driven both here and in 'sub' via the ref port - that being the point of this test
  // verilator lint_off MULTIDRIVEN
  int x;
  // verilator lint_on MULTIDRIVEN
  int w = 15;

  sub s (
      clk,
      cyc,
      x
  );
  subtask st (.z(w));
  logic p = 1'b0;
  logic r = 1'b0;
  subimplicit si (
      .p(p),
      .clk(clk),
      .cyc(cyc),
      .r(r)
  );

  int aq[int][$];
  int qf[$][3];
  sx_t sq[$];
  int aqq[int][$][$];
  int dq[][$];
  sq_t as_[int];
  subnested sn (
      .r_aq(aq),
      .r_qf(qf),
      .r_sq(sq),
      .r_aqq(aqq),
      .r_dq(dq),
      .r_as(as_)
  );
  holderx ha ();
  holderx hu ();
  holderx hs ();
  midhier mh ();
  subrw u_abs (.r($root.t.ha.x));
  for (genvar i = 2; i < 4; ++i) begin : g
    int gx = 0;
  end
  subrw u_gen (.r(g[3].gx));
  if (1) begin : gn
    int nx;
    subrw u_top (.r(t.ha.blk.bx));
  end
  subrw u_gn (.r(gn.nx));
  int rx;
  subref u_ref (.rr(rx));
  initial begin
    #3;
    `checkd(rx, 1188)  // Written through both ports, one after the other
    `checkd(u_refref.seen, 188)
  end
  subrw #(
      .D(2),
      .ADD(1000)
  ) u_refref (
      .r(t.u_ref.rr)
  );
  ifc ifa ();
  ifc ifb ();
  subif u_ifa (.ip(ifa));
  subif u_ifb (.ip(ifb));
  ifc ifc_ ();
  ifc ifd ();
  subifmp u_ifc (.ip(ifc_));
  subifmp u_ifd (.ip(ifd));
  ifn ifn_ ();
  subnest u_nest (.p(ifn_));
  int bq[$:4];
  subbq u_bq (.r(bq));
  ifs ifsa ();
  ifs ifsb ();
  subswap u_swa (.bus(ifsa));
  subswap u_swb (.bus(ifsb));
  // A connection in a generate block names that block's instance, also beside one of the
  // same name outside it
  holderx hg ();
  if (1) begin : gs
    holderx hg ();
    subrw u_gs (.r(hg.x));
  end
  if (1) begin : gs2
    holderx hg2 ();
    subrw u_gs2 (.r(hg2.x));
  end
  // Also from a block nested in the one naming the instance, and in a loop
  if (1) begin : gs3
    holderx hg ();
    if (1) begin : inner
      subrw u_gs3 (.r(hg.x));
    end
  end
  for (genvar i = 0; i < 2; ++i) begin : gsl
    holderx hg ();
    if (1) begin : inner
      subrw u_gsl (.r(hg.x));
    end
  end
  logic [8:1] off8;
  // verilator lint_off ASCRANGE
  logic [0:7] rev8;
  // verilator lint_on ASCRANGE
  subrange u_range (
      .r_off(off8),
      .r_rev(rev8)
  );
  initial begin
    ifn_.inner.x = 17;
    ifn_.x = 90;
    bq = '{41, 42};
    ha.blk.bx = 86;
    gn.nx = 87;
    rx = 88;
    ifa.v = 1;
    ifb.v = 2;
    mh.hm.blk.bx = 89;
    ifc_.v = 3;
    ifc_.w = 300;
    ifd.v = 4;
    ifd.w = 400;
    ifsa.a = 5;
    ifsa.b = 6;
    ifsb.a = 7;
    ifsb.b = 8;
    hg.x = 77;
    gs.hg.x = 91;
    gs2.hg2.x = 92;
    gs3.hg.x = 93;
    gsl[0].hg.x = 94;
    gsl[1].hg.x = 95;
    #2;
    `checkd(ifc_.v, 103)
    `checkd(ifc_.w, 300)
    `checkd(ifd.v, 104)
    `checkd(ifd.w, 400)
    `checkd(u_nest.a.seen, 17)
    `checkd(ifn_.inner.x, 117)
    `checkd(ifn_.x, 90)
    `checkd(ifsa.a, 1005)
    `checkd(ifsa.b, 106)
    `checkd(ifsb.a, 1007)
    `checkd(ifsb.b, 108)
    `checkd(hg.x, 77)
    `checkd(gs.hg.x, 191)
    `checkd(gs2.hg2.x, 192)
    `checkd(gs3.hg.x, 193)
    `checkd(gsl[0].hg.x, 194)
    `checkd(gsl[1].hg.x, 195)
    `checkd(gn.u_top.seen, 86)
    `checkd(ha.blk.bx, 186)
    `checkd(u_gn.seen, 87)
    `checkd(gn.nx, 187)
    `checkd(ifa.v, 101)
    `checkd(ifb.v, 102)
    `checkd(mh.u_inst.seen, 89)
    `checkd(mh.hm.blk.bx, 189)
    // Guards: a packed port of another range, already bound
    `checkd(off8, 8'h01)
    `checkd(rev8, 8'h80)  // The port's most significant bit
  end
  initial begin
    ha.x = 81;
    hu.x = 82;
    hs.x = 83;
    mh.hm.x = 84;
    g[3].gx = 85;
    #2;
    `checkd(u_abs.seen, 81)
    `checkd(mh.u_up.seen, 82)
    `checkd(mh.u_sib.seen, 83)
    `checkd(mh.u_own.seen, 84)
    `checkd(u_gen.seen, 85)
    `checkd(ha.x, 181)
    `checkd(hu.x, 182)
    `checkd(hs.x, 183)
    `checkd(mh.hm.x, 184)
    `checkd(g[3].gx, 185)
    `checkd(g[2].gx, 0)
  end
  holder h ();
  subhier sh (
      .r_i(h.i),
      .r_q(h.q),
      .r_aq(h.aq)
  );
  initial begin
    h.i = 61;
    h.q = '{0, 62};
    h.aq[42] = '{0, 63};
    #2;
    `checkd(h.i, 71)  // Written by 'sh'
    `checkd(h.q[1], 72)
    `checkd(h.aq[42][1], 73)
  end
  initial begin
    aq[42] = '{11, 31};
    qf.push_back('{1, 2, 32});
    sq = '{'{x: 1}, '{x: 33}};
    aqq[1] = '{'{3, 34}};
    dq = new[1];
    dq[0] = '{4, 35};
    as_[5].q = '{5, 36};
    #2;
    `checkd(aq[42][1], 41)  // Written by 'sn'
    `checkd(qf[0][2], 42)
    `checkd(sq[1].x, 43)
    `checkd(aqq[1][0][1], 44)
    `checkd(dq[0][1], 45)
    `checkd(as_[5].q[1], 46)
    aq[42][0] = 51;
    as_[5].q[0] = 56;
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 2) begin
      `checkd(x, 100)  // Written by 's'
      `checkd(p, 1'b1)  // Written by 'si'
      `checkd(r, 1'b1)  // Written by 'si'
    end
    else if (cyc == 3) begin
      x <= 200;
    end
    else if (cyc == 4) begin
      `checkd(x, 200)
      st.check(15);
      w = 16;
      st.check(16);
    end
    else if (cyc == 5) begin
      `checkd(w, 16)
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule
