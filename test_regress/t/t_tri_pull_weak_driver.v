// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A pull drives with pull strength, so it overrides weaker drivers and loses to stronger
// ones (IEEE 1800-2023 28.11, 28.12)

module leaf (
    inout wire [2:0] p
);
  wire [2:0] q = p;
endmodule

// Drivers of unequal strengths for 0 and 1, of output ports
module unequal_leaf (
    input logic en,
    input logic d,
    output wire o,
    output wire t
);
  assign (strong0, weak1) o = d;
  assign (strong0, weak1) t = en ? d : 1'bz;
endmodule

// An output port driving 0 with pull strength
module pull0_leaf (
    output wire o
);
  assign (pull0, pull1) o = 1'b0;
endmodule

module t;
  logic en = 1'b1;

  wire a;  // pull1 beats weak0
  assign (weak0, weak1) a = 1'b0;
  pullup (a);

  wire b;  // strong0 beats pull1
  assign (strong0, strong1) b = 1'b0;
  pullup (b);

  wire c;  // pull0 beats weak1
  assign (weak0, weak1) c = 1'b1;
  pulldown (c);

  wire d;  // supply1 when enabled, else the pull
  assign (supply0, supply1) d = en ? 1'b0 : 1'bz;
  pullup (d);

  wire e;  // The pull whether or not the weak driver is enabled
  assign (weak0, weak1) e = en ? 1'b0 : 1'bz;
  pullup (e);

  wire g;  // A weak pull alone
  pullup (weak1) (g);

  wire [2:0] f;  // Strong when enabled; else pull1 on bit 2 beats weak0, bits 1:0 weak0
  assign f = en ? 3'b011 : 3'bzzz;
  assign (weak0, weak1) f = 3'b000;
  pullup (f[2]);
  leaf u (f);

  // A driver of unequal strengths drives its 0s and its 1s each with its own strength
  logic v = 1'b1;
  wire h;  // Strong 0, else pull0 beats weak1
  assign (strong0, weak1) h = v;
  pulldown (h);
  wire i;  // Strong 0 beats pull1
  assign (strong0, weak1) i = v;
  pullup (i);
  wire j;  // Strong 1, else pull0
  assign (weak0, strong1) j = v;
  pulldown (j);
  wire k;  // Strong 1, else pull1 beats weak0
  assign (weak0, strong1) k = v;
  pullup (k);
  wire [3:0] n;  // Pulled bits only
  assign (strong0, weak1) n = {4{v}};
  pulldown (n[0]);
  pulldown (n[1]);
  wire [69:0] w;  // Pulled bits only, of a vector wider than a word
  assign (strong0, weak1) w = {70{v}};
  pulldown (w[69]);
  pulldown (w[0]);
  wire p;  // Strong 0 when enabled, else the pull
  assign (strong0, weak1) p = en ? v : 1'bz;
  pullup (p);
  wire q, r;  // The same through output ports
  pulldown (q);
  pulldown (r);
  unequal_leaf ul (
      .en(en),
      .d(v),
      .o(q),
      .t(r)
  );
  // A pull 0 of one output port between the strong 0 and weak 1 of another
  // verilator lint_off MULTIDRIVEN
  wire s, s_o;
  // verilator lint_on MULTIDRIVEN
  pull0_leaf up (.o(s));
  unequal_leaf us (
      .en(en),
      .d(v),
      .o(s_o),
      .t(s)
  );

  initial begin
    #1;
    `checkh(a, 1'b1);
    `checkh(b, 1'b0);
    `checkh(c, 1'b0);
    `checkh(d, 1'b0);
    `checkh(e, 1'b1);
    `checkh(g, 1'b1);
    `checkh(f, 3'b011);
    `checkh(u.q, 3'b011);
    `checkh(h, 1'b0);
    `checkh(i, 1'b1);
    `checkh(j, 1'b1);
    `checkh(k, 1'b1);
    `checkh(n, 4'b1100);
    `checkh(w, 70'h1f_ffff_ffff_ffff_fffe);
    `checkh(p, 1'b1);
    `checkh(q, 1'b0);
    `checkh(r, 1'b0);
    `checkh(s, 1'b0);
    v = 1'b0;
    #1;
    `checkh(h, 1'b0);
    `checkh(i, 1'b0);
    `checkh(j, 1'b0);
    `checkh(k, 1'b1);
    `checkh(n, 4'b0000);
    `checkh(w, 70'h0);
    `checkh(p, 1'b0);
    `checkh(q, 1'b0);
    `checkh(r, 1'b0);
    en = 1'b0;
    #1;
    `checkh(p, 1'b1);
    `checkh(d, 1'b1);
    `checkh(e, 1'b1);
    `checkh(f, 3'b100);
    `checkh(u.q, 3'b100);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
