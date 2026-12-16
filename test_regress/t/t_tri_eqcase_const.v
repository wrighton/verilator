// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A tristate variable compared with a constant without z matches it only where it is driven

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module pull_o (
    output wire [1:0] o
);
  pullup pu0 (o[0]);
  pulldown pd1 (o[1]);
endmodule

// A module's inout port, read in the module where a driver of its connection may drive it
module inout_cmp (
    inout [6:0] d,
    input oe,
    input [6:0] v,
    output is_zero,
    output not_zero,
    output is_v,
    output logic [1:0] sel
);
  assign d = oe ? v : 'z;
  assign is_zero = d === 7'h00;
  assign not_zero = d !== 7'h00;
  assign is_v = d === 7'h49;
  always_comb
    case (d)
      7'h00: sel = 1;
      7'h49: sel = 2;
      default: sel = 0;
    endcase
endmodule

module t;
  logic [1:0] u;  // Procedurally high impedance
  logic signed [1:0] s;  // Procedurally high impedance, signed
  logic en;
  wire [1:0] w;  // Driven by an enable
  wire [1:0] cp;  // Pulled by a cell, so not high impedance
  assign w = en ? 2'b01 : 2'bzz;
  pull_o u_cp (.o(cp));

  initial begin
    u = 2'b0z;
    s = 2'sbzz;
    en = 1'b0;
    #1;
    `checkd(u === 2'b00, 1'b0);
    `checkd(u !== 2'b00, 1'b1);
    `checkd(2'b00 === u, 1'b0);
    `checkd(u[1] === 1'b0, 1'b1);
    `checkd(u === 2'b0x, 1'b0);
    `checkd(u === 2'b0z, 1'b1);
    `checkd(s === 4'sb0000, 1'b0);
    `checkd(s === 2'sb00, 1'b0);
    `checkd(w === 2'b00, 1'b0);
    `checkd(w !== 2'b01, 1'b1);
    `checkd(w[0] === 1'b0, 1'b0);
    `checkd(cp === 2'b01, 1'b1);

    u = 2'b00;
    s = 2'sb11;
    en = 1'b1;
    #1;
    `checkd(u === 2'b00, 1'b1);
    `checkd(u !== 2'b00, 1'b0);
    `checkd(s === 4'sb1111, 1'b1);
    `checkd(w === 2'b01, 1'b1);
    `checkd(w === 2'b00, 1'b0);
  end

  // Test: an inout port of a module, undriven, driven to 0 by the parent and driven to a value
  // by the module, compared in the module and on the parent's net
  wire [6:0] m_bus;
  logic m_oe = 0;
  logic m_pen = 0;
  logic [6:0] m_v = 0;
  logic [6:0] m_pv = 0;
  wire m_is_zero, m_not_zero, m_is_v;
  wire [1:0] m_sel;
  inout_cmp u_m (
      m_bus,
      m_oe,
      m_v,
      m_is_zero,
      m_not_zero,
      m_is_v,
      m_sel
  );
  assign m_bus = m_pen ? m_pv : 'z;
  initial begin
    logic [1:0] bus_sel;
    #1;
    `checkd(m_is_zero, 1'b0);
    `checkd(m_not_zero, 1'b1);
    `checkd(m_is_v, 1'b0);
    `checkd(m_sel, 0);
    `checkd(m_bus === 7'h00, 1'b0);
    `checkd(m_bus !== 7'h00, 1'b1);
    `checkd(m_bus === 7'bz, 1'b1);
    m_pen = 1;
    #1;
    `checkd(m_is_zero, 1'b1);
    `checkd(m_not_zero, 1'b0);
    `checkd(m_sel, 1);
    `checkd(m_bus === 7'h00, 1'b1);
    `checkd(m_bus !== 7'h00, 1'b0);
    case (m_bus)
      7'h00: bus_sel = 1;
      default: bus_sel = 0;
    endcase
    `checkd(bus_sel, 1);
    m_pen = 0;
    m_oe = 1;
    m_v = 7'h49;
    #1;
    `checkd(m_is_zero, 1'b0);
    `checkd(m_not_zero, 1'b1);
    `checkd(m_is_v, 1'b1);
    `checkd(m_sel, 2);
    `checkd(m_bus === 7'h49, 1'b1);
    `checkd(m_bus !== 7'h00, 1'b1);
    case (m_bus)
      7'h00: bus_sel = 1;
      7'h49: bus_sel = 2;
      default: bus_sel = 0;
    endcase
    `checkd(bus_sel, 2);
    m_oe = 0;
    #1;
    `checkd(m_is_zero, 1'b0);
    `checkd(m_sel, 0);
    `checkd(m_bus === 7'h49, 1'b0);
    case (m_bus)
      7'h00: bus_sel = 1;
      7'h49: bus_sel = 2;
      default: bus_sel = 0;
    endcase
    `checkd(bus_sel, 0);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
