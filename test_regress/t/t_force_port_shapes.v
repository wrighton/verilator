// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%h exp=%h\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// Forced input ports fed from inout ports through nets of several shapes read as their
// sources are driven, from every module, and designs without z keep working

// Two nets read from one net
module sh_diamond_leaf (
    input wire [1:0] p
);
endmodule

module sh_diamond (
    inout wire p
);
  wire u = p;
  wire v = u;
  wire w = u;
  wire [1:0] bits = {v, w};
  sh_diamond_leaf leaf (bits);
endmodule

// Outputs forwarding the inout port, the reader declared before or after the writer
module sh_order_leaf (
    input wire p
);
endmodule

module sh_order_src (
    input wire p,
    output wire q
);
  assign q = p;
endmodule

module sh_order (
    inout wire p
);
  wire a, b;
  sh_order_leaf l (a);
  sh_order_src f (
      p,
      a
  );
  sh_order_src g (
      p,
      b
  );
  sh_order_leaf m (b);
endmodule

// A forwarded output narrower than the net it drives
module sh_width_u (
    input wire p,
    output wire q
);
  assign q = p;
endmodule

module sh_width_s (
    input wire p,
    output wire signed q
);
  assign q = p;
endmodule

// A force of one bit
module sh_bit_leaf (
    input wire [1:0] p
);
endmodule

module sh_bit (
    inout wire [1:0] p
);
  wire [1:0] u = p;
  sh_bit_leaf leaf (u);
endmodule

// A forced port read from another module than the one forcing it
module sh_obs_leaf (
    input wire p
);
endmodule

module sh_obs (
    inout wire p
);
  wire s;
  assign s = p;
  sh_obs_leaf l (s);
endmodule

module sh_observer;
  initial begin
    #0.5;
    `checkh({t.obs.l.p === 1'bz, t.obs.l.p === 1'b0}, 2'b10);
    #1;
    `checkh({t.obs.l.p === 1'bz, t.obs.l.p === 1'b0}, 2'b01);
  end
endmodule

// A variable select of a variable port, which is never z
module sh_varsel_leaf (
    input wire p
);
endmodule

module sh_varsel (
    input bit [1:0] src,
    input bit idx
);
  wire w = src[idx];
  sh_varsel_leaf l (w);
endmodule

// Drivers of one strength
module sh_strength (
    input bit a,
    input bit b,
    output wire w
);
  wire first = a;
  assign (strong1, strong0) w = first;
  assign (strong1, strong0) w = b;
endmodule

// A bitwise operator on nets that are never z
module sh_xor_sink (
    inout wire p
);
endmodule

// A hierarchical reference into an instance of the forwarding module
module sh_rel_src (
    inout wire p
);
endmodule

module sh_rel (
    inout wire n,
    output wire o
);
  sh_rel_src s (n);
  assign o = s.p;
endmodule

module t;
  logic en = 1;
  logic d = 0;

  wire diamond_n = en ? d : 1'bz;
  sh_diamond diamond (diamond_n);

  wire order_n = en ? d : 1'bz;
  sh_order order (order_n);

  logic width_en = 0;
  logic width_alt = 0;
  wire width_n = width_en ? 1'b1 : 1'bz;
  wire [2:0] wu, ws, wu_tri, ws_tri;
  // verilator lint_off WIDTHEXPAND
  // verilator lint_off WIDTHTRUNC
  sh_width_u wu0 (
      width_n,
      wu
  );
  sh_width_s ws0 (
      width_n,
      ws
  );
  sh_width_u wu1 (
      width_n,
      wu_tri
  );
  sh_width_s ws1 (
      width_n,
      ws_tri
  );
  // verilator lint_on WIDTHTRUNC
  // verilator lint_on WIDTHEXPAND
  assign wu_tri = width_alt ? 3'b001 : 3'bzzz;
  assign ws_tri = width_alt ? 3'b001 : 3'bzzz;

  wire [1:0] bit_n = en ? {d, d} : 2'bzz;
  sh_bit bits (bit_n);

  logic obs_en = 0;
  wire obs_n = obs_en ? d : 1'bz;
  sh_obs obs (obs_n);
  sh_observer observer ();

  bit [1:0] varsel_src = 2'b01;
  bit varsel_idx = 0;
  sh_varsel varsel (
      varsel_src,
      varsel_idx
  );

  bit strength_a = 0, strength_b = 0;
  wire strength_w;
  sh_strength strength (
      strength_a,
      strength_b,
      strength_w
  );

  bit xor_a = 0, xor_b = 0;
  wire xor_x = xor_a, xor_y = xor_b;
  wire xor_w = xor_x ^ xor_y;
  sh_xor_sink xor_s (xor_w);

  logic rel_en = 0;
  wire rel_n = rel_en ? d : 1'bz;
  wire rel_o;
  sh_rel rel (
      rel_n,
      rel_o
  );

  initial begin
    #1;
    // Driven 0
    `checkh({diamond.leaf.p === 2'bzz, diamond.leaf.p === 2'b00}, 2'b01);
    `checkh({order.l.p === 1'bz, order.m.p === 1'bz}, 2'b00);
    `checkh(bits.leaf.p === 2'b00, 1'b1);
    `checkh({obs.l.p === 1'bz, obs.l.p === 1'b0}, 2'b10);
    `checkh({wu === 3'b00z, wu_tri === 3'b00z, ws === 3'bzzz, ws_tri === 3'bzzz}, 4'b1111);
    `checkh(varsel.l.p, 1'b1);
    `checkh(strength_w, 1'b0);
    `checkh(xor_w, 1'b0);
    `checkh(rel_o === 1'bz, 1'b1);
    // Forced, one bit to z
    force diamond.leaf.p = 2'b00;
    force order.l.p = 1'b0;
    force order.m.p = 1'b0;
    force bits.leaf.p[0] = 1'bz;
    force varsel.l.p = 1'b0;
    strength_b = 1;
    force strength.first = 1'b1;
    xor_a = 1;
    obs_en = 1;
    width_en = 1;
    #1;
    `checkh({diamond.leaf.p === 2'bzz, diamond.leaf.p === 2'b00}, 2'b01);
    `checkh({bits.leaf.p === 2'b00, bits.leaf.p[0] === 1'b0, bits.leaf.p[0] === 1'bz}, 3'b001);
    `checkh({obs.l.p === 1'bz, obs.l.p === 1'b0}, 2'b01);
    `checkh({wu === 3'b001, wu_tri === 3'b001, ws === 3'b111, ws_tri === 3'b111}, 4'b1111);
    `checkh(varsel.l.p, 1'b0);
    `checkh(strength_w, 1'b1);
    `checkh(xor_w, 1'b1);
    force xor_s.p = 1'b0;
    #1;
    `checkh(xor_w, 1'b0);
    // Released
    release diamond.leaf.p;
    release order.l.p;
    release order.m.p;
    release bits.leaf.p[0];
    release varsel.l.p;
    release xor_s.p;
    strength_a = 1;
    release strength.first;
    varsel_idx = 1;
    #1;
    `checkh(bits.leaf.p === 2'b00, 1'b1);
    `checkh(varsel.l.p, 1'b0);
    `checkh(strength_w, 1'b1);
    `checkh(xor_w, 1'b1);
    // Undriven
    en = 0;
    #1;
    `checkh({diamond.leaf.p === 2'bzz, diamond.leaf.p === 2'b00}, 2'b10);
    `checkh({order.l.p === 1'bz, order.m.p === 1'bz}, 2'b11);
    `checkh(bits.leaf.p === 2'bzz, 1'b1);
    force obs.l.p = 1'b1;
    #1;
    `checkh(obs.l.p, 1'b1);
    release obs.l.p;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
