// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Case equality and case statements on interface nets compare the nets' enables: a net driven
// 'z matches only 'z

// A net tristate in its interface
interface ifc_local (
    input logic en
);
  wire [1:0] v;
  assign v = en ? 2'b10 : 'z;
  wire is00 = v === 2'b00;
  wire is10 = v === 2'b10;
  modport mp(input v);
  int sel;
  always_comb
    case (v)
      2'b00: sel = 0;
      2'b10: sel = 2;
      default: sel = 9;
    endcase
endinterface

// Comparisons through a modport port
module port_rd (
    ifc_local.mp p,
    output logic is00,
    output logic is10
);
  assign is00 = p.v === 2'b00;
  assign is10 = p.v === 2'b10;
endmodule

// A net driven 'z by another module only
interface ifc_ext;
  wire [1:0] v;
  wire is00 = v === 2'b00;
  wire is01 = v === 2'b01;
endinterface

// A net driven by its interface and from another module, without 'z
interface ifc_plain (
    input logic [1:0] d
);
  wire [1:0] v;
  assign v = d;
endinterface

// A pulled net driven 'z by another module
interface ifc_pull;
  tri1 [1:0] v;
endinterface

module t;
  logic en = 0;
  logic [1:0] d = 2'b00;
  ifc_local i_local (en);
  logic p_is00, p_is10;
  port_rd u_port_rd (
      i_local,
      p_is00,
      p_is10
  );
  ifc_ext i_ext ();
  assign i_ext.v = en ? 2'b01 : 'z;
  ifc_plain i_plain (d);
  ifc_pull i_pull ();
  assign i_pull.v[0] = en ? 1'b0 : 1'bz;

  initial begin
    #1;
    `checkh(i_local.v === 2'bzz, 1'b1);
    `checkh(i_local.v === 2'b00, 1'b0);
    `checkh(i_local.v[1] === 1'b0, 1'b0);
    `checkh(i_local.sel, 9);
    `checkh(i_local.is00, 1'b0);
    `checkh(i_local.is10, 1'b0);
    `checkh(p_is00, 1'b0);
    `checkh(p_is10, 1'b0);
    `checkh(i_ext.v === 2'bzz, 1'b1);
    `checkh(i_ext.v === 2'b00, 1'b0);
    `checkh(i_ext.is00, 1'b0);
    `checkh(i_ext.is01, 1'b0);
    `checkh(i_plain.v === 2'b00, 1'b1);
    `checkh(i_pull.v === 2'b11, 1'b1);
    en = 1;
    d = 2'b11;
    #1;
    `checkh(i_local.v === 2'b10, 1'b1);
    `checkh(i_local.v === 2'bzz, 1'b0);
    `checkh(i_local.v[1] === 1'b1, 1'b1);
    `checkh(i_local.sel, 2);
    `checkh(i_local.is00, 1'b0);
    `checkh(i_local.is10, 1'b1);
    `checkh(p_is00, 1'b0);
    `checkh(p_is10, 1'b1);
    `checkh(i_ext.v === 2'b01, 1'b1);
    `checkh(i_ext.is00, 1'b0);
    `checkh(i_ext.is01, 1'b1);
    `checkh(i_ext.v[1:0] === 2'b0z, 1'b0);
    `checkh(i_plain.v === 2'b11, 1'b1);
    `checkh(i_pull.v === 2'b10, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
