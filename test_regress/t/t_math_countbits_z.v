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
// resolved from its drivers (6.6.1), also when read through ports or forced (10.6.2)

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

module r_forced (
    input wire [6:0] p,
    input logic go
);
  wire [6:0] k = 7'h2a;
  r_relay y (p);
  always @* begin
    if (go) force p = k;
    else release p;
  end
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
    `checkd($countbits(c, pen, 1'bz, en), (en ? 0 : 3)
            + (pen || en ? $countones(c[3:0]) + (en ? $countones(raw[6:4]) : 0) : 0)
            + (!pen || !en ? 4 - $countones(c[3:0]) + (en ? 3 - $countones(raw[6:4]) : 0) : 0));
    `checkd($countbits(c, 1'bz, 2'bx0, 1'b1), 7);
    `checkd($countbits(raw, 2'bx0), 7 - $countones(raw));
    `checkd($countbits(raw, 2'bx1, 2'b1x), $countones(raw));
    `checkd($countbits(pc, 1'bz), en ? 0 : 6);
    `checkd(ra.m, 0);
    `checkd(rb.m, en ? 0 : 7);
    `checkd(rc.m, en ? 0 : 3);
    `checkd(ya.u.m, 0);
    `checkd(yb.u.m, en ? 0 : 7);
    `checkd(yc.u.m, en ? 0 : 3);
  end

  pulldown (pd[0]);

  // A two-state value has no z or x bits, also counted in a function
  function automatic int ones_and_z(bit [6:0] v);
    return $countbits(v, 2'bxz, 1'b1);
  endfunction
  int xonly;
  always_comb xonly = $countbits(raw, 1'bx, 3'b01x);
  always @(posedge clk) begin
    `checkd(ones_and_z(raw), $countones(raw));
    `checkd(xonly, 0);
  end

  // A control with a side effect, beside a constant one control, is evaluated once
  int calls = 0;
  function automatic logic ctl_once();
    ++calls;
    return 1'b1;
  endfunction
  always @(posedge clk) begin
    if (cyc == 3) begin
      // verilator lint_off SIDEEFFECT
      `checkd($countbits(c, 1'b1, ctl_once(), 1'bz), $countones(c[3:0]) + (en ? $countones(raw[6:4]) : 3));
      // verilator lint_on SIDEEFFECT
      `checkd(calls, 1);
      // verilator lint_off SIDEEFFECT
      `checkd($countbits(c, ctl_once(), 1'b1, 1'bz), $countones(c[3:0]) + (en ? $countones(raw[6:4]) : 3));
      // verilator lint_on SIDEEFFECT
      `checkd(calls, 2);
    end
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
    `checkd(io.m, en || pen ? 0 : 7);
    `checkd($countbits(e, 1'bz), en || pen ? 0 : 7);
  end

  // A net forced to a driven, an all z and a partly z net
  wire [6:0] f = raw;
  wire [6:0] fb = en ? raw : 'z;
  wire [6:0] fc = {en ? raw[6:4] : 3'bzzz, raw[3:0]};
  always @(posedge clk) begin
    if (cyc == 8) force f = fb;
    if (cyc == 12) force f = fc;
    if (cyc == 16) release f;
    if (cyc > 8 && cyc < 12) `checkd($countbits(f, 1'bz), en ? 0 : 7);
    if (cyc > 12 && cyc < 16) `checkd($countbits(f, 1'bz), en ? 0 : 3);
    if (cyc < 8 || cyc > 16) `checkd($countbits(f, 1'bz), 0);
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
  end

  // An input port connected to a tristate net, forced to a driven net, read two levels below
  logic go = 1'b0;
  wire [6:0] g = en ? raw : 'z;
  r_forced rf (
      g,
      go
  );
  always @(posedge clk) begin
    go <= cyc >= 4 && cyc < 8;
    `checkd(rf.y.u.m, go ? 0 : en ? 0 : 7);
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
