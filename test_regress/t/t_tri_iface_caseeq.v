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

// An inout port, compared in its interface, and through a reference or a virtual interface
// elsewhere: it compares the net its connection resolves to
interface ifc_port (
    inout wire [3:0] d
);
  wire is11zz = d === 4'b11zz;
  wire is1110 = d === 4'b1110;
endinterface
// An inout port compared only through a virtual interface
interface ifc_vport (
    inout wire [3:0] d
);
endinterface
module port_ref_rd (
    ifc_port p,
    output logic is11zz,
    output logic is1110
);
  assign is11zz = p.d === 4'b11zz;
  assign is1110 = p.d === 4'b1110;
endmodule

// Nets read only through virtual interfaces
interface ifc_vif;
  wire [1:0] n;
  // An own driver, and an external one
  wire [1:0] m;
  logic [1:0] own = 2'b01;
  assign m = own;
  // A pulled net
  wire [1:0] pl;
  assign (pull0, pull1) pl = 2'b00;
  modport mp(input n);
endinterface

class VifChk;
  virtual ifc_vif v;
  virtual ifc_vif.mp vm;
  function new(virtual ifc_vif vi);
    v = vi;
    vm = vi;
  endfunction
  function bit nZ();
    return v.n === 2'bzz;
  endfunction
  function bit n00();
    return v.n === 2'b00;
  endfunction
  function bit mpZ();
    return vm.n === 2'bzz;
  endfunction
  function bit m01();
    return v.m === 2'b01;
  endfunction
  function bit plZ();
    return v.pl === 2'bzz;
  endfunction
  function bit pl00();
    return v.pl === 2'b00;
  endfunction
  function int nSel();
    // verilator lint_off CASEWITHX
    case (v.n)
      2'b00: return 0;
      2'bzz: return 1;
      default: return 9;
    endcase
    // verilator lint_on CASEWITHX
  endfunction
endclass

// Comparisons through a virtual interface, in a class
class ExtChk;
  virtual ifc_ext v;
  function new(virtual ifc_ext vi);
    v = vi;
  endfunction
  function bit isZ();
    return v.v === 2'bzz;
  endfunction
  function bit is00();
    return v.v === 2'b00;
  endfunction
  function bit isNot00();
    return v.v !== 2'b00;
  endfunction
  function bit bit1Is0();
    return v.v[1] === 1'b0;
  endfunction
  function int sel();
    case (v.v)
      2'b00: return 0;
      2'b01: return 1;
      default: return 9;
    endcase
  endfunction
endclass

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
  ifc_vif i_vif[2] ();
  logic off = 0;
  assign i_vif[0].n = en ? 2'b00 : 'z;
  assign i_vif[0].m = off ? 2'b10 : 'z;
  assign i_vif[0].pl = en ? 2'b10 : 'z;
  // Through virtual interfaces
  virtual ifc_ext vi_ext = i_ext;
  virtual ifc_plain vi_plain = i_plain;
  virtual ifc_pull vi_pull = i_pull;

  initial begin
    ExtChk chk;
    VifChk vchk0;
    VifChk vchk1;
    chk = new(i_ext);
    vchk0 = new(i_vif[0]);
    vchk1 = new(i_vif[1]);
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
    `checkh(chk.isZ(), 1'b1);
    `checkh(chk.is00(), 1'b0);
    `checkh(chk.isNot00(), 1'b1);
    `checkh(chk.bit1Is0(), 1'b0);
    `checkh(chk.sel(), 9);
    `checkh(vi_ext.v === 2'bzz, 1'b1);
    `checkh(vi_ext.v === 2'b00, 1'b0);
    `checkh(vi_plain.v === 2'b00, 1'b1);
    `checkh(vi_pull.v === 2'b11, 1'b1);
    `checkh(vchk0.nZ(), 1'b1);
    `checkh(vchk0.n00(), 1'b0);
    `checkh(vchk0.mpZ(), 1'b1);
    `checkh(vchk0.nSel(), 1);
    `checkh(vchk0.m01(), 1'b1);
    `checkh(vchk0.plZ(), 1'b0);
    `checkh(vchk0.pl00(), 1'b1);
    `checkh(vchk1.nZ(), 1'b1);
    `checkh(vchk1.n00(), 1'b0);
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
    `checkh(chk.isZ(), 1'b0);
    `checkh(chk.is00(), 1'b0);
    `checkh(chk.isNot00(), 1'b1);
    `checkh(chk.bit1Is0(), 1'b1);
    `checkh(chk.sel(), 1);
    `checkh(vi_ext.v === 2'b01, 1'b1);
    `checkh(vi_ext.v === 2'bzz, 1'b0);
    `checkh(vi_plain.v === 2'b11, 1'b1);
    `checkh(vi_pull.v === 2'b10, 1'b1);
    `checkh(vchk0.nZ(), 1'b0);
    `checkh(vchk0.n00(), 1'b1);
    `checkh(vchk0.mpZ(), 1'b0);
    `checkh(vchk0.nSel(), 0);
    `checkh(vchk0.m01(), 1'b1);
    `checkh(vchk0.plZ(), 1'b0);
    `checkh(vchk0.pl00(), 1'b0);
    `checkh(vchk1.nZ(), 1'b1);
    `checkh(vchk1.n00(), 1'b0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
  // Test: an inout port of an interface, its connection pulled up on the upper bits and driven
  // on the lower ones
  wire [3:0] n_port;
  pullup (n_port[3]);
  pullup (n_port[2]);
  logic port_en = 1'b0;
  assign n_port[1:0] = port_en ? 2'b10 : 2'bzz;
  ifc_port i_port (n_port);
  logic port_is11zz, port_is1110;
  port_ref_rd u_port_ref_rd (
      i_port,
      port_is11zz,
      port_is1110
  );
  virtual ifc_port vi_port = i_port;
  wire [3:0] n_vport;
  pullup (n_vport[3]);
  pullup (n_vport[2]);
  assign n_vport[1:0] = port_en ? 2'b10 : 2'bzz;
  ifc_vport i_vport (n_vport);
  virtual ifc_vport vi_vport = i_vport;
  initial begin
    #1;
    `checkh(i_port.is11zz, 1'b1);
    `checkh(i_port.is1110, 1'b0);
    `checkh(port_is11zz, 1'b1);
    `checkh(i_port.d === 4'b11zz, 1'b1);
    `checkh(vi_port.d === 4'b11zz, 1'b1);
    `checkh(vi_vport.d === 4'b11zz, 1'b1);
    port_en = 1'b1;
    #1;
    `checkh(i_port.is11zz, 1'b0);
    `checkh(i_port.is1110, 1'b1);
    `checkh(port_is1110, 1'b1);
    `checkh(i_port.d === 4'b1110, 1'b1);
    `checkh(vi_port.d === 4'b1110, 1'b1);
    `checkh(vi_port.d === 4'b11zz, 1'b0);
    `checkh(vi_vport.d === 4'b1110, 1'b1);
    `checkh(vi_vport.d === 4'b11zz, 1'b0);
  end
endmodule
