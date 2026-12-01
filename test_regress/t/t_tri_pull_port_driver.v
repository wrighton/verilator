// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A port drives the net it connects to with the strength of the drivers in its module, so a
// pull outside overrides weaker drivers inside (IEEE 1800-2023 23.3.3.7, 28.11, 28.12)

module weak0_out (
    output wire o
);
  assign (weak0, weak1) o = 1'b0;
endmodule

module weak1_out (
    output wire o
);
  assign (weak0, weak1) o = 1'b1;
endmodule

module strong0_out (
    output wire o
);
  assign o = 1'b0;
endmodule

module weak1_tri_out (
    input en,
    output wire o
);
  assign (weak0, weak1) o = en ? 1'b1 : 1'bz;
endmodule

module weak0_inout (
    inout wire o
);
  assign (weak0, weak1) o = 1'b0;
endmodule

module mixed_out (
    output wire o
);
  assign (weak0, weak1) o = 1'b1;
  assign o = 1'b0;
endmodule

module weak_buf_out (
    input i,
    output wire o
);
  buf (weak0, weak1) (o, i);
endmodule

module nested_out (
    output wire o
);
  weak0_out u (o);
endmodule

module nested_tri_out (
    input en,
    output wire o
);
  weak1_tri_out u (
      en,
      o
  );
endmodule

module weak0_bus_out (
    output wire [1:0] o
);
  assign (weak0, weak1) o = 2'b00;
endmodule

module t;
  logic en = 1'b0;

  wire a;  // pull1 beats weak0
  weak0_out ua (a);
  pullup (a);

  wire b;  // strong0 beats pull1
  strong0_out ub (b);
  pullup (b);

  wire c;  // pull0 beats weak1
  weak1_out uc (c);
  pulldown (c);

  wire d;  // pull0 beats weak1, or z
  weak1_tri_out ud (
      en,
      d
  );
  pulldown (d);

  wire e;  // pull1 beats weak0 through an inout
  weak0_inout ue (e);
  pullup (e);

  wire f;  // strong0 already beats weak1 inside
  mixed_out uf (f);
  pullup (f);

  wire g;  // pull1 beats a weak0 gate
  weak_buf_out ug (
      1'b0,
      g
  );
  pullup (g);

  wire h;  // pull1 beats weak0 through two ports
  nested_out uh (h);
  pullup (h);

  wire i;  // pull0 beats weak1, or z, through two ports
  nested_tri_out ui (
      en,
      i
  );
  pulldown (i);

  wire [1:0] j;  // pull1 beats weak0 on the pulled bit
  weak0_bus_out uj (j);
  pullup (j[1]);

  initial begin
    #1;
    `checkh(a, 1'b1);
    `checkh(b, 1'b0);
    `checkh(c, 1'b0);
    `checkh(d, 1'b0);
    `checkh(e, 1'b1);
    `checkh(f, 1'b0);
    `checkh(g, 1'b1);
    `checkh(h, 1'b1);
    `checkh(i, 1'b0);
    `checkh(j, 2'b10);
    en = 1'b1;
    #1;
    `checkh(d, 1'b0);
    `checkh(i, 1'b0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
