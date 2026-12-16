// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A port whose drivers have differing strengths, connected to a net with another driver
module leaf (
    inout wire [1:0] p,
    input logic e0,
    input logic e1
);
  assign (weak0, weak1) p = e0 ? 2'b01 : 'z;
  assign p = e1 ? 2'b10 : 'z;
endmodule

// A weak and a pull driver, each of which may be high impedance
module weak_pull (
    inout wire p,
    input logic ew,
    input logic ep
);
  assign (weak0, weak1) p = ew ? 1'b1 : 1'bz;
  assign (pull0, pull1) p = ep ? 1'b0 : 1'bz;
endmodule

// A strong driver that is never high impedance, with a stronger driver that may be
module sup_leaf (
    inout wire p,
    input logic d,
    input logic e
);
  assign p = d;
  assign (supply0, supply1) p = e ? 1'b1 : 1'bz;
endmodule

// A supply output of an instance, with a strong driver, both driving an output port
module sup_out (
    output wire o,
    input logic d
);
  assign (supply0, supply1) o = d;
endmodule
// verilator lint_off MULTIDRIVEN
module sup_out_leaf (
    output wire p,
    input logic d
);
  sup_out c (
      p,
      d
  );
  assign p = !d;
endmodule
// verilator lint_on MULTIDRIVEN

// A weak output of an instance, with a pull, both driving an output port
module weak_out (
    output wire o,
    input logic d
);
  assign (weak0, weak1) o = d;
endmodule
// verilator lint_off MULTIDRIVEN
module pull_leaf (
    output wire p,
    input logic d
);
  weak_out c (
      p,
      d
  );
  assign (pull0, pull1) p = d;
endmodule
// verilator lint_on MULTIDRIVEN

// Shapes of drivers of a port, against drivers of its net, that resolve wrong
module c012_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign (supply0, supply1) p = e0 ? 7'h2a : 'z;
  assign (weak0, weak1) p = e1 ? 7'h15 : 'z;
endmodule

interface c027_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign p = e0 ? 7'h2a : 'z;
  assign (supply0, supply1) p = e1 ? 7'h15 : 'z;
endinterface

module c040_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign (weak0, weak1) p = e0 ? 7'h2a : 'z;
  assign (pull0, pull1) p = e1 ? 7'h15 : 'z;
endmodule

module c051_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign (pull0, pull1) p = e0 ? 7'h2a : 'z;
  assign p = e1 ? 7'h15 : 'z;
endmodule

module c083_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign (weak0, weak1) p = e0 ? 7'h2a : 'z;
  assign p = e1 ? 7'h15 : 'z;
endmodule

module c086_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign (supply0, supply1) p = e0 ? 7'h2a : 'z;
  assign (weak0, weak1) p = e1 ? 7'h15 : 'z;
endmodule

module c089_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign p = e0 ? 7'h2a : 'z;
  assign (weak0, weak1) p = e1 ? 7'h15 : 'z;
endmodule

module c103_port (
    inout wire [6:0] p,
    input logic e0,
    input logic e1
);
  assign (supply0, supply1) p = e0 ? 7'h2a : 'z;
  assign p = e1 ? 7'h15 : 'z;
endmodule

// A weak and a pull driver of two bits, each of which may be high impedance
module weak_pull2 (
    inout wire [1:0] p,
    input logic ew,
    input logic ep
);
  assign (weak0, weak1) p = ew ? 2'b11 : 'z;
  assign (pull0, pull1) p = ep ? 2'b00 : 'z;
endmodule

// Outputs of instances of differing strengths driving an output port
// verilator lint_off MULTIDRIVEN
module cell_mixed (
    output wire p,
    input logic d
);
  weak_out c_weak (
      p,
      d
  );
  sup_out c_sup (
      p,
      !d
  );
endmodule
// verilator lint_on MULTIDRIVEN

module t (
    input logic e0,
    input logic e1,
    input logic e2,
    input logic d,
    input logic e3,
    output wire [1:0] n,
    output wire [1:0] n_pull,
    output wire n_out,
    output wire n_sup,
    output wire n_sup_out,
    output wire n_wp
);
  // Test: another driver of the net
  assign n = e2 ? 2'b11 : 'z;
  leaf u (
      n,
      e0,
      e1
  );
  // Test: a pull of the net
  pullup (n_pull[0]);
  pullup (n_pull[1]);
  leaf u_pull (
      n_pull,
      e0,
      e1
  );
  // Test: an output port, with another driver of the net
  assign n_out = e2 ? 1'b0 : 1'bz;
  pull_leaf u_out (
      n_out,
      d
  );
  // Test: a stronger driver that may be high impedance, with another driver of the net
  assign n_sup = e2 ? 1'b0 : 1'bz;
  sup_leaf u_sup (
      n_sup,
      d,
      e0
  );
  // Test: a stronger output of an instance driving an output port, with another driver
  assign n_sup_out = e2 ? 1'b0 : 1'bz;
  sup_out_leaf u_sup_out (
      n_sup_out,
      d
  );
  // Test: a driver of the net stronger than any driver of the port
  assign n_wp = e2 ? 1'b1 : 1'bz;
  weak_pull u_wp (
      n_wp,
      e0,
      e1
  );
  // Test: drivers of strengths supply and weak, against weak and strong
  wire [6:0] n_c012;
  assign (weak0, weak1) n_c012 = e2 ? 7'h4c : 'z;
  assign n_c012 = e3 ? 7'h33 : 'z;
  c012_port u_c012 (
      n_c012,
      e0,
      e1
  );
  // Test: drivers of strengths strong and supply, against strong and weak
  wire [6:0] n_c027;
  assign n_c027 = e2 ? 7'h4c : 'z;
  assign (weak0, weak1) n_c027 = e3 ? 7'h33 : 'z;
  c027_port u_c027 (
      n_c027,
      e0,
      e1
  );
  // Test: drivers of strengths weak and pull, against weak and strong
  wire [6:0] n_c040;
  assign (weak0, weak1) n_c040 = e2 ? 7'h4c : 'z;
  assign n_c040 = e3 ? 7'h33 : 'z;
  c040_port u_c040 (
      n_c040,
      e0,
      e1
  );
  // Test: drivers of strengths pull and strong, against pull and strong
  wire [6:0] n_c051;
  assign (pull0, pull1) n_c051 = e2 ? 7'h4c : 'z;
  assign n_c051 = e3 ? 7'h33 : 'z;
  c051_port u_c051 (
      n_c051,
      e0,
      e1
  );
  // Test: drivers of strengths weak and strong, against strong
  wire [6:0] n_c083;
  assign n_c083 = e2 ? 7'h4c : 'z;
  c083_port u_c083 (
      n_c083,
      e0,
      e1
  );
  // Test: drivers of strengths supply and weak, against strong and pull
  wire [6:0] n_c086;
  assign n_c086 = e2 ? 7'h4c : 'z;
  assign (pull0, pull1) n_c086 = e3 ? 7'h33 : 'z;
  c086_port u_c086 (
      n_c086,
      e0,
      e1
  );
  // Test: drivers of strengths strong and weak, against weak and strong
  wire [6:0] n_c089;
  assign (weak0, weak1) n_c089 = e2 ? 7'h4c : 'z;
  assign n_c089 = e3 ? 7'h33 : 'z;
  c089_port u_c089 (
      n_c089,
      e0,
      e1
  );
  // Test: drivers of strengths supply and strong, against strong and supply
  wire [6:0] n_c103;
  assign n_c103 = e2 ? 7'h4c : 'z;
  assign (supply0, supply1) n_c103 = e3 ? 7'h33 : 'z;
  c103_port u_c103 (
      n_c103,
      e0,
      e1
  );
  // Test: a variable driver of the net, never high impedance
  wire n_var;
  assign n_var = d;
  weak_pull u_var (
      n_var,
      e0,
      e1
  );
  // Test: a driver of the same bits, beside a constant driver of other bits
  wire [3:0] n_other;
  assign n_other[3:2] = 2'b10;
  assign n_other[1:0] = e2 ? 2'b00 : 'z;
  weak_pull2 u_other (
      n_other[1:0],
      e0,
      e1
  );
  // Test: outputs of instances of differing strengths, against another driver
  wire n_cells;
  assign n_cells = e2 ? 1'b1 : 1'bz;
  cell_mixed u_cells (
      n_cells,
      d
  );
  // Test: a constant driver of some of the same bits
  wire [3:0] n_part;
  assign n_part[2:1] = 2'b10;
  weak_pull2 u_part (
      n_part[1:0],
      e0,
      e1
  );
  // Test: a pull of the whole net
  wire [1:0] n_whole_pull;
  pullup (n_whole_pull);
  leaf u_whole_pull (
      n_whole_pull,
      e0,
      e1
  );
  // Test: a strong constant driver of the whole net
  wire [1:0] n_const;
  assign n_const = 2'b01;
  weak_pull2 u_const (
      n_const,
      e0,
      e1
  );
  // Test: a strong constant driver, beside a supply driver that may be high impedance
  wire [1:0] n_const_sup;
  assign n_const_sup = 2'b01;
  assign (supply0, supply1) n_const_sup = e2 ? 2'b11 : 'z;
  weak_pull2 u_const_sup (
      n_const_sup,
      e0,
      e1
  );
  // Test: a supply driver of a bit, never high impedance, beside a pull of the other
  wire [1:0] n_part_sup;
  assign (supply0, supply1) #1 n_part_sup[0] = 1'b1;
  pullup (n_part_sup[1]);
  weak_pull2 u_part_sup (
      n_part_sup,
      e0,
      e1
  );
endmodule
