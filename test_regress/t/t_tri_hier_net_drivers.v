// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A net of a module driven both in it and across hierarchy resolves all its drivers

module leaf (
    inout wire p
);
  wire q = p;
  wire [1:0] w;
  assign w[0] = p;
  wire rq = q;  // Read in its own module
endmodule

module sub_with_tri (
    input we
);
  tri [7:0] bus;
  assign bus = we ? 8'hAA : 8'hzz;
endmodule

// Each bit driven in the module and across hierarchy, either may be z
module bits (
    input [3:0] lm,
    input [3:0] ld
);
  wire [3:0] q;
  for (genvar i = 0; i < 4; ++i) begin : g_bit
    assign q[i] = lm[i] ? ld[i] : 1'bz;
  end
endmodule

module forced (
    input a
);
  wire q;
  assign q = a;
endmodule

module unpacked (
    input a
);
  wire q[2];
  assign q[0] = a;
endmodule

// verilator lint_off MULTIDRIVEN
module wired (
    input a
);
  wand q;
  assign q = a;
endmodule
// verilator lint_on MULTIDRIVEN

module delayed (
    input a
);
  wire #1 q;
  assign q = a;
endmodule

module weak_drv (
    input a
);
  wire q;
  assign (weak0, weak1) q = a;
endmodule

module many (
    input a
);
  wire [6:0] q;
  assign q = {7{a}};
endmodule

// A net driven there and across hierarchy from an inout port, whose connection is written
// through a hierarchical reference too
module rleaf (
    input wire x
);
endmodule

module xmid (
    inout wire p,
    output wire o
);
  wire [1:0] x;
  assign x[0] = p;
  wire fwd = p;
  rleaf f (fwd);
  assign o = x[0];
endmodule

module relay (
    output wire result
);
  // verilator lint_off MULTIDRIVEN
  wire n;
  // verilator lint_on MULTIDRIVEN
  xmid m (
      .p(n),
      .o(result)
  );
endmodule

// A bus driven in its module and by instances of two other modules across hierarchy, also
// pulled up
module bus_leaf (
    input le,
    input [6:0] lv
);
  wire [6:0] b;
  assign b = le ? lv : 7'bz;
  tri1 [6:0] pb;
  assign pb = le ? lv : 7'bz;
endmodule

module bus_writer1 (
    input we,
    input [6:0] wv
);
  assign t.u_bus.b = we ? wv : 7'bz;
  assign t.u_bus.pb = we ? wv : 7'bz;
endmodule

module bus_writer2 (
    input we,
    input [6:0] wv
);
  assign t.u_bus.b = we ? wv : 7'bz;
  assign t.u_bus.pb = we ? wv : 7'bz;
endmodule

// A module of two instances, each writing a net of its own instance of another, also in a
// generate block
module own_leaf (
    input le,
    input [6:0] lv
);
  wire [6:0] q;
  assign q = le ? lv : 7'bz;
endmodule

module own_wrap (
    input le,
    input [6:0] lv,
    input we,
    input [6:0] wv
);
  own_leaf u (
      le,
      lv
  );
  assign u.q = we ? wv : 7'bz;
  if (1) begin : g
    own_leaf u (
        le,
        lv
    );
  end
  assign g.u.q = we ? wv : 7'bz;
endmodule

module t;
  localparam int N = 16;

  bit en = 0;
  wire n = en ? 1'b0 : 'z;
  leaf u (n);
  leaf u2 (n);
  assign u.q = 1'b1;
  assign u.w[1] = 1'b1;
  assign u2.w[1] = 1'b0;

  logic sub_we = 1'b0;
  logic hier_we = 1'b0;
  sub_with_tri u_sub (.we(sub_we));
  assign u_sub.bus = hier_we ? 8'hBB : 8'hzz;

  logic [3:0] lm, ld, xm, xd;
  bits u_bits (
      .lm(lm),
      .ld(ld)
  );
  for (genvar i = 0; i < 4; ++i) begin : g_xbit
    assign u_bits.q[i] = xm[i] ? xd[i] : 1'bz;
  end

  logic fa = 1'b0;
  logic fb = 1'b0;
  forced u_forced (fa);
  assign u_forced.q = fb;

  logic ua = 1'b0;
  logic ub = 1'b1;
  unpacked u_unpacked (ua);
  assign u_unpacked.q[1] = ub;

  logic wa = 1'b1;
  logic wb = 1'b0;
  logic wbe = 1'b1;
  weak_drv u_weak (wa);
  assign u_weak.q = wbe ? wb : 1'bz;

  logic wda = 1'b1;
  logic wdb = 1'b0;
  wired u_wired (wda);
  assign u_wired.q = wdb;

  logic dla = 1'b0;
  logic dlb = 1'b0;
  delayed u_delayed (dla);
  assign u_delayed.q = dlb;

  logic rd = 1'b0;
  wire ro;
  relay u_relay (.result(ro));
  assign u_relay.m.x[1] = rd;
  assign u_relay.n = rd;

  logic ma = 1'b1;
  logic mb = 1'b1;
  for (genvar i = 0; i < N; ++i) begin : g_many
    many u_many (ma);
    assign u_many.q = {7{mb}};
  end

  // Test: drivers with exclusive enables
  logic [2:0] bus_en = 3'b000;
  bus_leaf u_bus (
      .le(bus_en[0]),
      .lv(7'h15)
  );
  bus_writer1 u_bus_w1 (
      .we(bus_en[1]),
      .wv(7'h2a)
  );
  bus_writer2 u_bus_w2 (
      .we(bus_en[2]),
      .wv(7'h4c)
  );
  initial begin
    #1;
    `checkh(u_bus.b === 7'bz, 1'b1);
    `checkh(u_bus.pb, 7'h7f);
    bus_en = 3'b001;
    #1;
    `checkh(u_bus.b, 7'h15);
    `checkh(u_bus.pb, 7'h15);
    bus_en = 3'b010;
    #1;
    `checkh(u_bus.b, 7'h2a);
    `checkh(u_bus.pb, 7'h2a);
    bus_en = 3'b100;
    #1;
    `checkh(u_bus.b, 7'h4c);
    `checkh(u_bus.pb, 7'h4c);
  end

  initial begin
    #1;
    `checkh(u.q, 1'b1);
    `checkh(u.q === 1'bz, 1'b0);
    `checkh(u.rq, 1'b1);
    `checkh(u.w[1], 1'b1);
    `checkh(u2.w[1], 1'b0);
    `checkh(u_sub.bus, 8'hzz);
    hier_we = 1'b1;
    #1;
    `checkh(u_sub.bus, 8'hbb);
    hier_we = 1'b0;
    sub_we = 1'b1;
    #1;
    `checkh(u_sub.bus, 8'haa);
    sub_we = 1'b0;
    #1;
    `checkh(u_sub.bus, 8'hzz);
    en = 1;
    #1;
    `checkh(u.w, 2'b10);
    `checkh(u.w === 2'bzz, 1'b0);
    `checkh(u2.w, 2'b00);
    `checkh(u2.q, 1'b0);
    // Per bit, against the resolution of the two drivers
    for (int i = 0; i < 200; ++i) begin
      {lm, ld, xm, xd} = 16'($urandom);
      // Conflicting drivers of a bit resolve to x, which is not checked
      xd = (xd & ~(lm & xm)) | (ld & lm & xm);
      #1;
      for (int b = 0; b < 4; ++b) begin
        `checkh(u_bits.q[b] === 1'bz, !lm[b] && !xm[b]);
        if (lm[b]) `checkh(u_bits.q[b], ld[b]);
        if (xm[b]) `checkh(u_bits.q[b], xd[b]);
      end
    end
    // A forced net, forced and released
    `checkh(u_forced.q, 1'b0);
    force u_forced.q = 1'b1;
    #1;
    `checkh(u_forced.q, 1'b1);
    release u_forced.q;
    fa = 1'b1;
    fb = 1'b1;
    #1;
    `checkh(u_forced.q, 1'b1);
    // An unpacked array net, an element driven in the module and one across hierarchy
    `checkh(u_unpacked.q[0], 1'b0);
    `checkh(u_unpacked.q[1], 1'b1);
    ua = 1'b1;
    ub = 1'b0;
    #1;
    `checkh(u_unpacked.q[0], 1'b1);
    `checkh(u_unpacked.q[1], 1'b0);
    // A strong driver across hierarchy over a weak one in the module, then the weak one alone
    `checkh(u_weak.q, 1'b0);
    wbe = 1'b0;
    #1;
    `checkh(u_weak.q, 1'b1);
    // A wired net and a net with a delay, each also driven across hierarchy
    `checkh(u_wired.q, 1'b0);
    `checkh(u_delayed.q, 1'b0);
    wdb = 1'b1;
    dla = 1'b1;
    dlb = 1'b1;
    #2;
    `checkh(u_wired.q, 1'b1);
    `checkh(u_delayed.q, 1'b1);
    // Many instances, each driven across hierarchy
    `checkh(ro, 1'b0);
    `checkh(u_relay.m.f.x === 1'bz, 1'b0);
    rd = 1'b1;
    #1;
    `checkh(ro, 1'b1);
    `checkh(u_relay.m.f.x === 1'bz, 1'b0);
    `checkh(g_many[0].u_many.q, 7'h7f);
    `checkh(g_many[N-1].u_many.q, 7'h7f);
    $write("*-* All Finished *-*\n");
    $finish;
  end
  // Test: instances writing nets of their own instances
  logic own_le1 = 1'b0;
  logic own_we1 = 1'b0;
  logic own_le2 = 1'b0;
  logic own_we2 = 1'b0;
  own_wrap u_own1 (
      own_le1,
      7'h15,
      own_we1,
      7'h2a
  );
  own_wrap u_own2 (
      own_le2,
      7'h33,
      own_we2,
      7'h4c
  );
  initial begin
    #1;
    `checkh(u_own1.u.q, 7'bz);
    `checkh(u_own2.g.u.q, 7'bz);
    own_we1 = 1'b1;
    own_le2 = 1'b1;
    #1;
    `checkh(u_own1.u.q, 7'h2a);
    `checkh(u_own1.g.u.q, 7'h2a);
    `checkh(u_own2.u.q, 7'h33);
    `checkh(u_own2.g.u.q, 7'h33);
    own_we1 = 1'b0;
    own_le1 = 1'b1;
    own_le2 = 1'b0;
    own_we2 = 1'b1;
    #1;
    `checkh(u_own1.u.q, 7'h15);
    `checkh(u_own1.g.u.q, 7'h15);
    `checkh(u_own2.u.q, 7'h4c);
    `checkh(u_own2.g.u.q, 7'h4c);
  end
endmodule
