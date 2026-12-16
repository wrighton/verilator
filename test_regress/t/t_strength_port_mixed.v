// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Ports whose drivers have differing strengths, connected to nets with other drivers whose
// values they resolve with right (IEEE 1800-2023 28.12): none of those of the same bits is
// stronger than a driver of the port and no stronger than strong, nor strong against a supply
// driver of the port, or a supply one, never high impedance, decides the value

// A weak and a strong driver, each of which may be high impedance
module weak_strong (
    inout wire [6:0] p,
    input logic ew,
    input logic es
);
  assign (weak0, weak1) p = ew ? 7'h2a : 'z;
  assign p = es ? 7'h15 : 'z;
endmodule

// A weak and a strong driver of two bits, each of which may be high impedance
module weak_strong2 (
    inout wire [1:0] p,
    input logic ew,
    input logic es
);
  assign (weak0, weak1) p = ew ? 2'b01 : 'z;
  assign p = es ? 2'b10 : 'z;
endmodule

// A supply driver, and a pull one, of two bits, each of which may be high impedance
module sup_child (
    inout wire [1:0] p,
    input logic e,
    input logic [1:0] v
);
  assign (supply0, supply1) p = e ? v : 'z;
endmodule
module pull_child (
    inout wire [1:0] p,
    input logic e,
    input logic [1:0] v
);
  assign (pull0, pull1) p = e ? v : 'z;
endmodule

// A strong driver that is never high impedance, and a weak one that may be
module strong_weak (
    inout wire [6:0] p,
    input logic [6:0] d,
    input logic ew
);
  assign p = d;
  assign (weak0, weak1) p = ew ? 7'h2a : 'z;
endmodule

module c026_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign p = e0 ? 7'h2a : 'z;
  assign (weak0, weak1) p = e1 ? 7'h15 : 'z;
endmodule

module c032_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign (pull0, pull1) p = e0 ? 7'h2a : 'z;
  assign p = e1 ? 7'h15 : 'z;
endmodule

module c042_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign (supply0, supply1) p = e0 ? 7'h2a : 'z;
  assign p = e1 ? 7'h15 : 'z;
endmodule

module c074_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign (pull0, pull1) p = e0 ? 7'h2a : 'z;
  assign (weak0, weak1) p = e1 ? 7'h15 : 'z;
endmodule

module c091_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign (pull0, pull1) p = e0 ? 7'h2a : 'z;
  assign (supply0, supply1) p = e1 ? 7'h15 : 'z;
endmodule

module c093_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign (supply0, supply1) p = e0 ? 7'h2a : 'z;
  assign p = e1 ? 7'h15 : 'z;
endmodule

module c095_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign (weak0, weak1) p = e0 ? 7'h2a : 'z;
  assign p = e1 ? 7'h15 : 'z;
endmodule

module c112_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign (supply0, supply1) p = e0 ? 7'h2a : 'z;
  assign (weak0, weak1) p = e1 ? 7'h15 : 'z;
endmodule

module t;
  logic e0 = 1'b1;
  logic e1 = 1'b0;
  logic eo = 1'b1;
  logic [6:0] d = 7'h33;

  // Test: a supply driver of the net that is never high impedance, beside a pull of a bit
  logic [6:0] d_sup = 7'h2b;
  wire [6:0] n_ws;
  assign (supply0, supply1) n_ws = d_sup;
  pullup (n_ws[0]);
  weak_strong u_ws (
      n_ws,
      e0,
      e1
  );
  // Test: a pull of the net, against a port driven strong
  wire [6:0] n_sw;
  assign (pull0, pull1) n_sw = eo ? 7'h7f : 'z;
  strong_weak u_sw (
      n_sw,
      d,
      e0
  );
  // Test: drivers, pulls and gates of other bits of the net
  logic bit_ew = 1'b1;
  logic bit_es = 1'b0;
  wire [3:0] n_bits_drv, n_bits_pull, n_bits_gate;
  assign n_bits_drv[3:2] = eo ? 2'b11 : 'z;
  weak_strong2 u_bits_drv (
      n_bits_drv[1:0],
      bit_ew,
      bit_es
  );
  pullup (n_bits_pull[3]);
  pullup (n_bits_pull[2]);
  weak_strong2 u_bits_pull (
      n_bits_pull[1:0],
      bit_ew,
      bit_es
  );
  bufif1 (n_bits_gate[2], 1'b1, eo);
  bufif1 (n_bits_gate[3], 1'b0, eo);
  weak_strong2 u_bits_gate (
      n_bits_gate[1:0],
      bit_ew,
      bit_es
  );
  initial begin
    #1;
    `checkh(n_bits_drv, 4'b1101);
    `checkh(n_bits_pull, 4'b1101);
    `checkh(n_bits_gate, 4'b0101);
    bit_es = 1'b1;
    #1;
    `checkh(n_bits_drv, 4'b1110);
    `checkh(n_bits_pull, 4'b1110);
    `checkh(n_bits_gate, 4'b0110);
  end
  // Test: a port on bits of a net, beside a driver of other bits of the port's strength, against
  // a weaker driver of the port's bits
  logic sel_e = 1'b0;
  logic [1:0] sel_v = 2'b10;
  logic [1:0] sel_w = 2'b01;
  wire [3:0] n_sel_sup, n_sel_pull;
  assign (supply0, supply1) n_sel_sup[3:2] = 2'b11;
  assign (weak0, weak1) n_sel_sup[1:0] = sel_w;
  sup_child u_sel_sup (
      n_sel_sup[1:0],
      sel_e,
      sel_v
  );
  assign (pull0, pull1) n_sel_pull[3:2] = 2'b11;
  assign (weak0, weak1) n_sel_pull[1:0] = sel_w;
  pull_child u_sel_pull (
      n_sel_pull[1:0],
      sel_e,
      sel_v
  );
  initial begin
    #1;
    `checkh(n_sel_sup, 4'b1101);
    `checkh(n_sel_pull, 4'b1101);
    sel_e = 1'b1;
    #1;
    `checkh(n_sel_sup, 4'b1110);
    `checkh(n_sel_pull, 4'b1110);
  end
  initial begin
    #1;
    `checkh(n_ws, 7'h2b);
    `checkh(n_sw, 7'h33);
    d = 7'h0e;
    #1;
    `checkh(n_sw, 7'h0e);
  end

  // Test: drivers of strengths strong and weak, against weak
  logic c026_e0, c026_e1, c026_e2;
  wire [6:0] n_c026;
  assign (weak0, weak1) n_c026 = c026_e2 ? 7'h4c : 'z;
  c026_port u_c026 (
      n_c026,
      c026_e0,
      c026_e1
  );
  // Test: drivers of strengths pull and strong, against pull and weak
  logic c032_e0, c032_e1, c032_e2, c032_e3;
  wire [6:0] n_c032;
  assign (pull0, pull1) n_c032 = c032_e2 ? 7'h4c : 'z;
  assign (weak0, weak1) n_c032 = c032_e3 ? 7'h33 : 'z;
  c032_port u_c032 (
      n_c032,
      c032_e0,
      c032_e1
  );
  // Test: drivers of strengths supply and strong, against supply and supply
  logic c042_e0, c042_e1, c042_e2, c042_e3;
  wire [6:0] n_c042;
  assign (supply0, supply1) n_c042 = c042_e2 ? 7'h4c : 'z;
  assign (supply0, supply1) n_c042 = c042_e3 ? 7'h33 : 'z;
  c042_port u_c042 (
      n_c042,
      c042_e0,
      c042_e1
  );
  // Test: drivers of strengths pull and weak, against weak and weak
  logic c074_e0, c074_e1, c074_e2, c074_e3;
  wire [6:0] n_c074;
  assign (weak0, weak1) n_c074 = c074_e2 ? 7'h4c : 'z;
  assign (weak0, weak1) n_c074 = c074_e3 ? 7'h33 : 'z;
  c074_port u_c074 (
      n_c074,
      c074_e0,
      c074_e1
  );
  // Test: drivers of strengths pull and supply, against pull and weak
  logic c091_e0, c091_e1, c091_e2, c091_e3;
  wire [6:0] n_c091;
  assign (pull0, pull1) n_c091 = c091_e2 ? 7'h4c : 'z;
  assign (weak0, weak1) n_c091 = c091_e3 ? 7'h33 : 'z;
  c091_port u_c091 (
      n_c091,
      c091_e0,
      c091_e1
  );
  // Test: drivers of strengths supply and strong, against weak and supply
  logic c093_e0, c093_e1, c093_e2, c093_e3;
  wire [6:0] n_c093;
  assign (weak0, weak1) n_c093 = c093_e2 ? 7'h4c : 'z;
  assign (supply0, supply1) n_c093 = c093_e3 ? 7'h33 : 'z;
  c093_port u_c093 (
      n_c093,
      c093_e0,
      c093_e1
  );
  // Test: drivers of strengths weak and strong, against supply and weak
  logic c095_e0, c095_e1, c095_e2, c095_e3;
  wire [6:0] n_c095;
  assign (supply0, supply1) n_c095 = c095_e2 ? 7'h4c : 'z;
  assign (weak0, weak1) n_c095 = c095_e3 ? 7'h33 : 'z;
  c095_port u_c095 (
      n_c095,
      c095_e0,
      c095_e1
  );
  // Test: drivers of strengths supply and weak, against supply and supply
  logic c112_e0, c112_e1, c112_e2, c112_e3;
  wire [6:0] n_c112;
  assign (supply0, supply1) n_c112 = c112_e2 ? 7'h4c : 'z;
  assign (supply0, supply1) n_c112 = c112_e3 ? 7'h33 : 'z;
  c112_port u_c112 (
      n_c112,
      c112_e0,
      c112_e1
  );
  initial begin
    #2;
    c026_e0 = 1'b0;
    c026_e1 = 1'b0;
    c026_e2 = 1'b1;
    #1;
    `checkh(n_c026, 7'h4c);
    c026_e0 = 1'b0;
    c026_e1 = 1'b1;
    c026_e2 = 1'b0;
    #1;
    `checkh(n_c026, 7'h15);
    c026_e0 = 1'b1;
    c026_e1 = 1'b0;
    c026_e2 = 1'b0;
    #1;
    `checkh(n_c026, 7'h2a);
    c026_e0 = 1'b1;
    c026_e1 = 1'b0;
    c026_e2 = 1'b1;
    #1;
    `checkh(n_c026, 7'h2a);
    c026_e0 = 1'b1;
    c026_e1 = 1'b1;
    c026_e2 = 1'b0;
    #1;
    `checkh(n_c026, 7'h2a);
    c026_e0 = 1'b1;
    c026_e1 = 1'b1;
    c026_e2 = 1'b1;
    #1;
    `checkh(n_c026, 7'h2a);
    c032_e0 = 1'b0;
    c032_e1 = 1'b0;
    c032_e2 = 1'b0;
    c032_e3 = 1'b1;
    #1;
    `checkh(n_c032, 7'h33);
    c032_e0 = 1'b0;
    c032_e1 = 1'b0;
    c032_e2 = 1'b1;
    c032_e3 = 1'b0;
    #1;
    `checkh(n_c032, 7'h4c);
    c032_e0 = 1'b0;
    c032_e1 = 1'b0;
    c032_e2 = 1'b1;
    c032_e3 = 1'b1;
    #1;
    `checkh(n_c032, 7'h4c);
    c032_e0 = 1'b0;
    c032_e1 = 1'b1;
    c032_e2 = 1'b0;
    c032_e3 = 1'b0;
    #1;
    `checkh(n_c032, 7'h15);
    c032_e0 = 1'b0;
    c032_e1 = 1'b1;
    c032_e2 = 1'b0;
    c032_e3 = 1'b1;
    #1;
    `checkh(n_c032, 7'h15);
    c032_e0 = 1'b0;
    c032_e1 = 1'b1;
    c032_e2 = 1'b1;
    c032_e3 = 1'b0;
    #1;
    `checkh(n_c032, 7'h15);
    c032_e0 = 1'b0;
    c032_e1 = 1'b1;
    c032_e2 = 1'b1;
    c032_e3 = 1'b1;
    #1;
    `checkh(n_c032, 7'h15);
    c032_e0 = 1'b1;
    c032_e1 = 1'b0;
    c032_e2 = 1'b0;
    c032_e3 = 1'b0;
    #1;
    `checkh(n_c032, 7'h2a);
    c032_e0 = 1'b1;
    c032_e1 = 1'b0;
    c032_e2 = 1'b0;
    c032_e3 = 1'b1;
    #1;
    `checkh(n_c032, 7'h2a);
    c032_e0 = 1'b1;
    c032_e1 = 1'b1;
    c032_e2 = 1'b0;
    c032_e3 = 1'b0;
    #1;
    `checkh(n_c032, 7'h15);
    c032_e0 = 1'b1;
    c032_e1 = 1'b1;
    c032_e2 = 1'b0;
    c032_e3 = 1'b1;
    #1;
    `checkh(n_c032, 7'h15);
    c032_e0 = 1'b1;
    c032_e1 = 1'b1;
    c032_e2 = 1'b1;
    c032_e3 = 1'b0;
    #1;
    `checkh(n_c032, 7'h15);
    c032_e0 = 1'b1;
    c032_e1 = 1'b1;
    c032_e2 = 1'b1;
    c032_e3 = 1'b1;
    #1;
    `checkh(n_c032, 7'h15);
    c042_e0 = 1'b0;
    c042_e1 = 1'b0;
    c042_e2 = 1'b0;
    c042_e3 = 1'b1;
    #1;
    `checkh(n_c042, 7'h33);
    c042_e0 = 1'b0;
    c042_e1 = 1'b0;
    c042_e2 = 1'b1;
    c042_e3 = 1'b0;
    #1;
    `checkh(n_c042, 7'h4c);
    c042_e0 = 1'b0;
    c042_e1 = 1'b1;
    c042_e2 = 1'b0;
    c042_e3 = 1'b0;
    #1;
    `checkh(n_c042, 7'h15);
    c042_e0 = 1'b0;
    c042_e1 = 1'b1;
    c042_e2 = 1'b0;
    c042_e3 = 1'b1;
    #1;
    `checkh(n_c042, 7'h33);
    c042_e0 = 1'b0;
    c042_e1 = 1'b1;
    c042_e2 = 1'b1;
    c042_e3 = 1'b0;
    #1;
    `checkh(n_c042, 7'h4c);
    c042_e0 = 1'b1;
    c042_e1 = 1'b0;
    c042_e2 = 1'b0;
    c042_e3 = 1'b0;
    #1;
    `checkh(n_c042, 7'h2a);
    c042_e0 = 1'b1;
    c042_e1 = 1'b1;
    c042_e2 = 1'b0;
    c042_e3 = 1'b0;
    #1;
    `checkh(n_c042, 7'h2a);
    c074_e0 = 1'b0;
    c074_e1 = 1'b0;
    c074_e2 = 1'b0;
    c074_e3 = 1'b1;
    #1;
    `checkh(n_c074, 7'h33);
    c074_e0 = 1'b0;
    c074_e1 = 1'b0;
    c074_e2 = 1'b1;
    c074_e3 = 1'b0;
    #1;
    `checkh(n_c074, 7'h4c);
    c074_e0 = 1'b0;
    c074_e1 = 1'b1;
    c074_e2 = 1'b0;
    c074_e3 = 1'b0;
    #1;
    `checkh(n_c074, 7'h15);
    c074_e0 = 1'b1;
    c074_e1 = 1'b0;
    c074_e2 = 1'b0;
    c074_e3 = 1'b0;
    #1;
    `checkh(n_c074, 7'h2a);
    c074_e0 = 1'b1;
    c074_e1 = 1'b0;
    c074_e2 = 1'b0;
    c074_e3 = 1'b1;
    #1;
    `checkh(n_c074, 7'h2a);
    c074_e0 = 1'b1;
    c074_e1 = 1'b0;
    c074_e2 = 1'b1;
    c074_e3 = 1'b0;
    #1;
    `checkh(n_c074, 7'h2a);
    c074_e0 = 1'b1;
    c074_e1 = 1'b0;
    c074_e2 = 1'b1;
    c074_e3 = 1'b1;
    #1;
    `checkh(n_c074, 7'h2a);
    c074_e0 = 1'b1;
    c074_e1 = 1'b1;
    c074_e2 = 1'b0;
    c074_e3 = 1'b0;
    #1;
    `checkh(n_c074, 7'h2a);
    c074_e0 = 1'b1;
    c074_e1 = 1'b1;
    c074_e2 = 1'b0;
    c074_e3 = 1'b1;
    #1;
    `checkh(n_c074, 7'h2a);
    c074_e0 = 1'b1;
    c074_e1 = 1'b1;
    c074_e2 = 1'b1;
    c074_e3 = 1'b0;
    #1;
    `checkh(n_c074, 7'h2a);
    c074_e0 = 1'b1;
    c074_e1 = 1'b1;
    c074_e2 = 1'b1;
    c074_e3 = 1'b1;
    #1;
    `checkh(n_c074, 7'h2a);
    c091_e0 = 1'b0;
    c091_e1 = 1'b0;
    c091_e2 = 1'b0;
    c091_e3 = 1'b1;
    #1;
    `checkh(n_c091, 7'h33);
    c091_e0 = 1'b0;
    c091_e1 = 1'b0;
    c091_e2 = 1'b1;
    c091_e3 = 1'b0;
    #1;
    `checkh(n_c091, 7'h4c);
    c091_e0 = 1'b0;
    c091_e1 = 1'b0;
    c091_e2 = 1'b1;
    c091_e3 = 1'b1;
    #1;
    `checkh(n_c091, 7'h4c);
    c091_e0 = 1'b0;
    c091_e1 = 1'b1;
    c091_e2 = 1'b0;
    c091_e3 = 1'b0;
    #1;
    `checkh(n_c091, 7'h15);
    c091_e0 = 1'b0;
    c091_e1 = 1'b1;
    c091_e2 = 1'b0;
    c091_e3 = 1'b1;
    #1;
    `checkh(n_c091, 7'h15);
    c091_e0 = 1'b0;
    c091_e1 = 1'b1;
    c091_e2 = 1'b1;
    c091_e3 = 1'b0;
    #1;
    `checkh(n_c091, 7'h15);
    c091_e0 = 1'b0;
    c091_e1 = 1'b1;
    c091_e2 = 1'b1;
    c091_e3 = 1'b1;
    #1;
    `checkh(n_c091, 7'h15);
    c091_e0 = 1'b1;
    c091_e1 = 1'b0;
    c091_e2 = 1'b0;
    c091_e3 = 1'b0;
    #1;
    `checkh(n_c091, 7'h2a);
    c091_e0 = 1'b1;
    c091_e1 = 1'b0;
    c091_e2 = 1'b0;
    c091_e3 = 1'b1;
    #1;
    `checkh(n_c091, 7'h2a);
    c091_e0 = 1'b1;
    c091_e1 = 1'b1;
    c091_e2 = 1'b0;
    c091_e3 = 1'b0;
    #1;
    `checkh(n_c091, 7'h15);
    c091_e0 = 1'b1;
    c091_e1 = 1'b1;
    c091_e2 = 1'b0;
    c091_e3 = 1'b1;
    #1;
    `checkh(n_c091, 7'h15);
    c091_e0 = 1'b1;
    c091_e1 = 1'b1;
    c091_e2 = 1'b1;
    c091_e3 = 1'b0;
    #1;
    `checkh(n_c091, 7'h15);
    c091_e0 = 1'b1;
    c091_e1 = 1'b1;
    c091_e2 = 1'b1;
    c091_e3 = 1'b1;
    #1;
    `checkh(n_c091, 7'h15);
    c093_e0 = 1'b0;
    c093_e1 = 1'b0;
    c093_e2 = 1'b0;
    c093_e3 = 1'b1;
    #1;
    `checkh(n_c093, 7'h33);
    c093_e0 = 1'b0;
    c093_e1 = 1'b0;
    c093_e2 = 1'b1;
    c093_e3 = 1'b0;
    #1;
    `checkh(n_c093, 7'h4c);
    c093_e0 = 1'b0;
    c093_e1 = 1'b0;
    c093_e2 = 1'b1;
    c093_e3 = 1'b1;
    #1;
    `checkh(n_c093, 7'h33);
    c093_e0 = 1'b0;
    c093_e1 = 1'b1;
    c093_e2 = 1'b0;
    c093_e3 = 1'b0;
    #1;
    `checkh(n_c093, 7'h15);
    c093_e0 = 1'b0;
    c093_e1 = 1'b1;
    c093_e2 = 1'b0;
    c093_e3 = 1'b1;
    #1;
    `checkh(n_c093, 7'h33);
    c093_e0 = 1'b0;
    c093_e1 = 1'b1;
    c093_e2 = 1'b1;
    c093_e3 = 1'b0;
    #1;
    `checkh(n_c093, 7'h15);
    c093_e0 = 1'b0;
    c093_e1 = 1'b1;
    c093_e2 = 1'b1;
    c093_e3 = 1'b1;
    #1;
    `checkh(n_c093, 7'h33);
    c093_e0 = 1'b1;
    c093_e1 = 1'b0;
    c093_e2 = 1'b0;
    c093_e3 = 1'b0;
    #1;
    `checkh(n_c093, 7'h2a);
    c093_e0 = 1'b1;
    c093_e1 = 1'b0;
    c093_e2 = 1'b1;
    c093_e3 = 1'b0;
    #1;
    `checkh(n_c093, 7'h2a);
    c093_e0 = 1'b1;
    c093_e1 = 1'b1;
    c093_e2 = 1'b0;
    c093_e3 = 1'b0;
    #1;
    `checkh(n_c093, 7'h2a);
    c093_e0 = 1'b1;
    c093_e1 = 1'b1;
    c093_e2 = 1'b1;
    c093_e3 = 1'b0;
    #1;
    `checkh(n_c093, 7'h2a);
    c095_e0 = 1'b0;
    c095_e1 = 1'b0;
    c095_e2 = 1'b0;
    c095_e3 = 1'b1;
    #1;
    `checkh(n_c095, 7'h33);
    c095_e0 = 1'b0;
    c095_e1 = 1'b0;
    c095_e2 = 1'b1;
    c095_e3 = 1'b0;
    #1;
    `checkh(n_c095, 7'h4c);
    c095_e0 = 1'b0;
    c095_e1 = 1'b0;
    c095_e2 = 1'b1;
    c095_e3 = 1'b1;
    #1;
    `checkh(n_c095, 7'h4c);
    c095_e0 = 1'b0;
    c095_e1 = 1'b1;
    c095_e2 = 1'b0;
    c095_e3 = 1'b0;
    #1;
    `checkh(n_c095, 7'h15);
    c095_e0 = 1'b0;
    c095_e1 = 1'b1;
    c095_e2 = 1'b0;
    c095_e3 = 1'b1;
    #1;
    `checkh(n_c095, 7'h15);
    c095_e0 = 1'b0;
    c095_e1 = 1'b1;
    c095_e2 = 1'b1;
    c095_e3 = 1'b0;
    #1;
    `checkh(n_c095, 7'h4c);
    c095_e0 = 1'b0;
    c095_e1 = 1'b1;
    c095_e2 = 1'b1;
    c095_e3 = 1'b1;
    #1;
    `checkh(n_c095, 7'h4c);
    c095_e0 = 1'b1;
    c095_e1 = 1'b0;
    c095_e2 = 1'b0;
    c095_e3 = 1'b0;
    #1;
    `checkh(n_c095, 7'h2a);
    c095_e0 = 1'b1;
    c095_e1 = 1'b0;
    c095_e2 = 1'b1;
    c095_e3 = 1'b0;
    #1;
    `checkh(n_c095, 7'h4c);
    c095_e0 = 1'b1;
    c095_e1 = 1'b0;
    c095_e2 = 1'b1;
    c095_e3 = 1'b1;
    #1;
    `checkh(n_c095, 7'h4c);
    c095_e0 = 1'b1;
    c095_e1 = 1'b1;
    c095_e2 = 1'b0;
    c095_e3 = 1'b0;
    #1;
    `checkh(n_c095, 7'h15);
    c095_e0 = 1'b1;
    c095_e1 = 1'b1;
    c095_e2 = 1'b0;
    c095_e3 = 1'b1;
    #1;
    `checkh(n_c095, 7'h15);
    c095_e0 = 1'b1;
    c095_e1 = 1'b1;
    c095_e2 = 1'b1;
    c095_e3 = 1'b0;
    #1;
    `checkh(n_c095, 7'h4c);
    c095_e0 = 1'b1;
    c095_e1 = 1'b1;
    c095_e2 = 1'b1;
    c095_e3 = 1'b1;
    #1;
    `checkh(n_c095, 7'h4c);
    c112_e0 = 1'b0;
    c112_e1 = 1'b0;
    c112_e2 = 1'b0;
    c112_e3 = 1'b1;
    #1;
    `checkh(n_c112, 7'h33);
    c112_e0 = 1'b0;
    c112_e1 = 1'b0;
    c112_e2 = 1'b1;
    c112_e3 = 1'b0;
    #1;
    `checkh(n_c112, 7'h4c);
    c112_e0 = 1'b0;
    c112_e1 = 1'b1;
    c112_e2 = 1'b0;
    c112_e3 = 1'b0;
    #1;
    `checkh(n_c112, 7'h15);
    c112_e0 = 1'b0;
    c112_e1 = 1'b1;
    c112_e2 = 1'b0;
    c112_e3 = 1'b1;
    #1;
    `checkh(n_c112, 7'h33);
    c112_e0 = 1'b0;
    c112_e1 = 1'b1;
    c112_e2 = 1'b1;
    c112_e3 = 1'b0;
    #1;
    `checkh(n_c112, 7'h4c);
    c112_e0 = 1'b1;
    c112_e1 = 1'b0;
    c112_e2 = 1'b0;
    c112_e3 = 1'b0;
    #1;
    `checkh(n_c112, 7'h2a);
    c112_e0 = 1'b1;
    c112_e1 = 1'b1;
    c112_e2 = 1'b0;
    c112_e3 = 1'b0;
    #1;
    `checkh(n_c112, 7'h2a);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
