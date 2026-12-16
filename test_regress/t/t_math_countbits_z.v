// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// $countbits with a 'z control counts the bits of a net that are z (IEEE 1800-2023 20.9), as
// resolved from its drivers (6.6.1), also when read through ports

module r_count (
    input wire [6:0] d
);
  wire [6:0] m = 7'($countbits(d, 1'bz));
endmodule

module r_relay (
    input wire [6:0] d
);
  r_count u (d);
endmodule

module r_inout (
    inout wire [6:0] e,
    input logic en
);
  assign e = en ? 7'h03 : 'z;
  wire [6:0] m = 7'($countbits(e, 1'bz));
endmodule

module r_bit (
    input bit [6:0] d
);
  wire [6:0] m = 7'($countbits(d, 1'bz));
endmodule

module r_out (
    output wire [6:0] y,
    input logic [6:0] v
);
  assign y = v;
  wire [6:0] m = 7'($countbits(y, 1'bz));
endmodule

module r_count1 (
    input wire d
);
  wire [6:0] m = 7'($countbits(d, 1'bz));
endmodule

module r_shape (
    input wire [1:0] p,
    output wire [2:0] y
);
  assign y = {p, 1'b0};
endmodule

module r_bit0 (
    output bit [1:0] o
);
  assign o[0] = 1'b1;
endmodule

module r_open (
    output wire [1:0] o
);
endmodule

module r_pair (
    input wire a,
    output int n
);
  assign n = $countbits(a, 2'bz0, 2'bz1);
endmodule

module r_pull (
    inout wire [6:0] p
);
  pullup (p[1]);
endmodule

module r_full (
    output wire [6:0] o
);
  assign o = 7'h2b;
endmodule

module r_part (
    output wire [3:0] o
);
  assign o[1:0] = 2'b01;
endmodule

module r_gpart (
    output wire [3:0] o
);
  r_part u (o);
endmodule

module r_proc (
    input logic [6:0] i,
    output logic [6:0] o
);
  always_comb o = i;
endmodule

module r_pass (
    input wire [6:0] i,
    output wire [6:0] o
);
  assign o = i;
endmodule

module r_none (
    output wire [3:0] o
);
endmodule

module t (
    input clk,
    output wire [6:0] o,
    output logic [3:0] ol,
    output wire [3:0] op
);
  int cyc = 0;
  logic [6:0] raw = 7'h11;
  logic en = 1'b0;
  logic pen = 1'b0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    raw <= raw * 7'd5 + 7'd3;
    en <= cyc[0];
    pen <= cyc[1];
  end

  // Driven, all z, partly z, and undriven nets, and nets with pulls
  wire [6:0] a = raw;
  wire [6:0] b = en ? raw : 'z;
  wire [6:0] c;
  assign c[3:0] = raw[3:0];
  assign c[6:4] = en ? raw[6:4] : 3'bzzz;
  wire [6:0] u;
  wire [69:0] w = {en ? raw : 7'bz, 63'h7fff_0000_ffff_0000};
  tri1 [6:0] p1 = en ? raw : 'z;
  wire [6:0] pd = en ? raw : 'z;
  wire [6:0] pc = en ? raw : 'z;
  r_pull rpc (pc);
  r_count ra (a);
  r_count rb (b);
  r_count rc (c);
  r_relay ya (a);
  r_relay yb (b);
  r_relay yc (c);
  int exp;
  always @(posedge clk) begin
    `checkd($countbits(a, 1'bz), 0);
    `checkd($countbits(b, 1'bz), en ? 0 : 7);
    `checkd($countbits(c, 1'bz), en ? 0 : 3);
    `checkd($countbits(u, 1'bz), 7);
    `checkd($countbits(w, 1'bz), en ? 0 : 7);
    `checkd($countbits(p1, 1'bz), 0);
    `checkd($countbits(pd, 1'bz), en ? 0 : 6);
    `checkd($countbits(c, 1'b1, 1'bz), $countones(c[3:0]) + (en ? $countones(raw[6:4]) : 3));
    `checkd($countbits(c, 1'bz, 1'b0), 7 - $countones(c[3:0]) - (en ? $countones(raw[6:4]) : 0));
    `checkd($countbits(raw, 1'bz, en), en ? $countones(raw) : 7 - $countones(raw));
    `checkd($countbits(c, 1'bz, 1'bx), en ? 0 : 3);
    `checkd($countbits(c, 1'bz, 2'bz0, 1'b1), 7);
    `checkd($countbits(c, 2'b0z), en ? 0 : 3);
    `checkd($countbits(c, 1'bz, 1'b0, en), en ? 7 : 7 - $countones(c[3:0]));
    `checkd($countbits(c, 1'bz, en), en ? $countones(raw) : 7 - $countones(c[3:0]));
    // Z bits, plus ones counted by a one control and zeros counted by a zero control
    exp = (en ? 0 : 3);
    if (pen || en) exp += $countones(c[3:0]) + (en ? $countones(raw[6:4]) : 0);
    if (!pen || !en) exp += 4 - $countones(c[3:0]) + (en ? 3 - $countones(raw[6:4]) : 0);
    `checkd($countbits(c, pen, 1'bz, en), exp);
    `checkd($countbits(c, 1'bz, 2'bx0, 1'b1), 7);
    `checkd($countbits(pc, 1'bz), en ? 0 : 6);
    `checkd(ra.m, 0);
    `checkd(rb.m, en ? 0 : 7);
    `checkd(rc.m, en ? 0 : 3);
    `checkd(ya.u.m, 0);
    `checkd(yb.u.m, en ? 0 : 7);
    `checkd(yc.u.m, en ? 0 : 3);
  end

  pulldown (pd[0]);

  // A net that bits of an instance output drive, which drives none
  wire [1:0] ao;
  wire [1:0] wo;
  r_open rop2 (ao);
  assign wo[1] = ao[1];
  assign wo[0] = ao[0];
  assign wo = en ? 2'b11 : 2'bzz;
  always @(posedge clk) begin
    if (!en) `checkd($countbits(wo, 1'bz), 2);
  end

  // A one-bit input that a two-state variable drives, read by several instances
  bit bsrc = 1'b0;
  int npair1;
  int npair2;
  wire wsrc = raw[0];
  r_pair rpa1 (
      bsrc,
      npair1
  );
  r_pair rpa2 (
      wsrc,
      npair2
  );
  always @(posedge clk) begin
    bsrc <= raw[1];
    `checkd(npair1, 1);
    `checkd(npair2, 1);
  end

  // Z bits not counted: a two-state conversion has none, and a control whose z is above its
  // lowest bit counts the bits its lowest bit matches
  typedef bit [6:0] bits_t;
  always @(posedge clk) begin
    `checkd($countbits(bits_t'(b), 1'bz), 0);
    `checkd($countbits(c, 2'bz0, 2'bz1), en ? 7 : 4);
    `checkd($countbits(c, 2'bz0), 4 - $countones(c[3:0]) + (en ? 3 - $countones(raw[6:4]) : 0));
  end

  // A net driven both by a tristate driver and by an instance output that leaves bits z
  wire [6:0] tt;
  wire [6:0] ta;
  r_part rta (ta[3:0]);
  assign tt = ta;
  assign tt[6:2] = en ? raw[6:2] : 'z;
  always @(posedge clk) begin
    `checkd($countbits(tt, 1'bz), en ? 0 : 5);
    if (en) `checkd(tt, {raw[6:2], 2'b01});
  end

  // Bits of a variable that no driver writes hold a value, never z
  logic [1:0] lv;
  assign lv[0] = raw[0];
  tri1 [1:0] tv;
  r_bit0 rb0 (tv);
  always @(posedge clk) begin
    `checkd($countbits(lv, 1'bz), 0);
    `checkd(lv[1] === 1'bz, 1'b0);
    `checkd(tv, 2'b01);
    `checkd($countbits(tv, 1'bz), 0);
  end

  // A two-state value has no z or x bits, also counted in a function
  function automatic int ones_and_z(bit [6:0] v);
    return $countbits(v, 2'bxz, 1'b1);
  endfunction
  always @(posedge clk) begin
    `checkd(ones_and_z(raw), $countones(raw));
  end

  // Top-level ports, a two-state variable and port, and an output read below the top
  assign o = raw;
  assign ol = raw[3:0];
  bit [6:0] bv;
  always_comb bv = en ? raw : 'z;
  r_bit rbit (b);
  wire [6:0] y;
  r_out ro (
      y,
      raw
  );
  always @(posedge clk) begin
    `checkd($countbits(clk, 1'bz), 0);
    `checkd($countbits(o, 1'bz), 0);
    `checkd($countbits(ol, 1'bz), 0);
    `checkd($countbits(bv, 1'bz), 0);
    `checkd(rbit.m, 0);
    `checkd(ro.m, 0);
  end

  // An inout port driven from either side
  wire [6:0] e;
  assign e = pen ? 7'h03 : 'z;
  r_inout io (
      e,
      en
  );
  always @(posedge clk) begin
    `checkd($countbits(e, 1'bz), en || pen ? 0 : 7);
  end

  // Nets driven by instance outputs, all of whose bits, or some, the instances drive
  wire [6:0] ca;
  r_full rfa (ca);
  wire [6:0] cp;
  r_part rpp (cp[3:0]);
  wire [6:0] cs;
  r_part rps (cs[5:2]);
  assign cs[0] = raw[0];
  wire [3:0] cg;
  r_gpart rgg (cg);
  wire [6:0] cv;
  r_proc rpv (
      raw,
      cv
  );
  wire [6:0] cf;
  r_pass rpf (
      b,
      cf
  );
  assign op[0] = raw[0];
  r_count rcp (cp);
  r_count rop ({3'b000, op});
  wire [3:0] cn;
  assign cn[2] = en ? raw[0] : 1'bz;
  r_none rcn (cn);
  logic [1:0] idx = 2'd1;
  wire [3:0] ci;
  assign ci[idx] = raw[1];
  assign ci[3:2] = raw[3:2];
  assign ci[0] = raw[0];
  r_count rci ({3'b000, ci});
  always @(posedge clk) begin
    `checkd($countbits(ca, 1'bz), 0);
    `checkd($countbits(cp, 1'bz), 5);
    `checkd($countbits(cs, 1'bz), 4);
    `checkd($countbits(cs, 1'bz, 1'b1), 4 + $countones(raw[0]) + 1);
    `checkd($countbits(cg, 1'bz), 2);
    `checkd($countbits(cv, 1'bz), 0);
    `checkd($countbits(cf, 1'bz), en ? 0 : 7);
    `checkd($countbits(op, 1'bz), 3);
    `checkd(rcp.m, 5);
    `checkd(rop.m, 3);
    `checkd($countbits(cn, 1'bz), en ? 3 : 4);
    `checkd($countbits(ci, 1'bz), 0);
    `checkd(rci.m, 0);
    // So does case equality with z (IEEE 1800-2023 11.4.5)
    `checkd(cp[3] === 1'bz, 1'b1);
    `checkd(cg[1] === 1'bz, 1'b0);
  end

  // A driven bit of a net partly z
  wire [2:0] sv;
  r_shape rsh (
      b[1:0],
      sv
  );
  wire sq = sv[0];
  r_count1 rsq (sq);
  always @(posedge clk) begin
    `checkd(rsq.m, 0);
  end

  always @(posedge clk) begin
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
