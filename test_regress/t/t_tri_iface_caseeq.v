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
  int sel;
  always_comb
    // verilator lint_off CASEWITHX
    case (d)
      4'b11zz: sel = 1;
      4'b1110: sel = 2;
      default: sel = 9;
    endcase
  // verilator lint_on CASEWITHX
  int sel_any;
  always @*
    // verilator lint_off CASEWITHX
    case (d)
      4'b11zz: sel_any = 1;
      default: sel_any = 9;
    endcase
  // verilator lint_on CASEWITHX
  function automatic int selz();
    casez (d)
      4'b1111: return 1;
      default: return 9;
    endcase
  endfunction
endinterface
// An inout port compared only through a virtual interface
interface ifc_cport (
    inout wire [3:0] d
);
endinterface
interface ifc_xw (
    inout wire [1:0] d
);
endinterface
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

// An input port of an interface, compared in the interface by a case statement, through a
// modport, a reference and virtual interfaces
interface ifc_in (
    input wire [3:0] d
);
  int sel;
  always_comb
    // verilator lint_off CASEWITHX
    case (d)
      4'b11zz: sel = 1;
      4'b1110: sel = 2;
      default: sel = 9;
    endcase
  // verilator lint_on CASEWITHX
  modport rd(input d);
endinterface
// An input port of an interface nothing in it reads
interface ifc_in_bare (
    input wire [3:0] d
);
endinterface
// An input port compared in the interface by a case statement, of one instance
interface ifc_in_one (
    input wire [3:0] d
);
  int sel;
  always_comb
    // verilator lint_off CASEWITHX
    case (d)
      4'b11zz: sel = 1;
      4'b1110: sel = 2;
      4'bzzzz: sel = 3;
      default: sel = 9;
    endcase
  // verilator lint_on CASEWITHX
endinterface

// Input ports of one and two bits nothing in the interface reads, one connected to a forced
// net, and pulled ones
interface ifc_in_b1 (
    input wire d
);
endinterface
interface ifc_in_b2 (
    input wire [1:0] d
);
endinterface
interface ifc_in_f (
    input wire [1:0] d
);
endinterface
interface ifc_in_t0 (
    input tri0 [1:0] d
);
endinterface
interface ifc_in_t1 (
    input tri1 [1:0] d
);
endinterface

// Outputs driving the connections of such ports
module in_drv8 (
    output wire [7:0] o
);
  assign o = 8'b11100000;
endmodule
module in_drv4 (
    output wire [3:0] o
);
  assign o = 4'b1110;
endmodule
// Passes its input on, which another instance leaves undriven
module in_pass (
    input wire [3:0] i,
    output wire [3:0] o
);
  assign o = i;
endmodule
// An input port a case without z items reads
interface ifc_in_pz (
    input wire [3:0] d
);
  int sel;
  always_comb
    case (d)
      4'b1100: sel = 5;
      default: sel = 9;
    endcase
endinterface
// An input port a case with a duplicate z item reads
interface ifc_in_dz (
    input wire [3:0] d
);
  int sel;
  always_comb
    // verilator lint_off CASEWITHX
    case (d)
      4'b11zz: sel = 1;
      4'b11zz: sel = 2;
      4'b1110: sel = 3;
      default: sel = 9;
    endcase
  // verilator lint_on CASEWITHX
endinterface
module in_drv2 (
    output wire [1:0] o
);
  assign o = 2'b11;
endmodule
module in_drvv8 (
    output logic [7:0] o
);
  assign o = 8'b11101110;
endmodule
module in_drvvz (
    output logic [3:0] o
);
  assign o = 4'b11zz;
endmodule
typedef struct packed {
  logic [3:0] hi;
  logic [3:0] lo;
} in_pair_t;
module in_drvs (
    output in_pair_t o
);
  assign o = '{hi: 4'b1110, lo: 4'b0000};
endmodule
// Drives the upper bits of a net of the top through a reference
module in_xw_drv;
  assign t.n_in_xw[3:2] = 2'b11;
endmodule

module in_rd (
    ifc_in.rd p,
    output logic is11zz
);
  assign is11zz = p.d === 4'b11zz;
endmodule
class InChk;
  virtual ifc_in v;
  function bit is11zz();
    return v.d === 4'b11zz;
  endfunction
endclass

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

// A case statement on a module's input port with an item other than a constant
module fcase (
    input wire [1:0] a,
    output int sel
);
  logic [1:0] v = 2'b01;
  always_comb
    case (a)
      v: sel = 1;
      2'b00: sel = 2;
      default: sel = 9;
    endcase
endmodule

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
  // Test: an input port of an interface, its connection driven on the upper bits, and on the
  // lower ones from the second step
  wire [3:0] n_in;
  assign n_in[3:2] = 2'b11;
  assign n_in[1:0] = port_en ? 2'b10 : 2'bzz;
  ifc_in i_in (n_in);
  logic in_is11zz;
  in_rd u_in_rd (
      i_in,
      in_is11zz
  );
  virtual ifc_in vi_in = i_in;
  wire [3:0] n_in_hi;
  assign n_in_hi[3:2] = 2'b11;
  ifc_in i_in_hi (n_in_hi);
  virtual ifc_in vi_in_hi = i_in_hi;
  // Test: such ports connected to a select or a concatenation of nets only outputs drive, a net
  // only an output drives, one with its upper bit undriven, and one driven partly through a
  // reference
  wire [7:0] n_in_sel;
  in_drv8 u_in_sel (n_in_sel);
  ifc_in i_in_sel (n_in_sel[7:4]);
  wire [1:0] n_in_c1;
  wire [1:0] n_in_c2;
  in_drv2 u_in_c1 (n_in_c1);
  ifc_in i_in_cat ({n_in_c1, n_in_c2});
  wire [3:0] n_in_out;
  in_drv4 u_in_out (n_in_out);
  ifc_in i_in_out (n_in_out);
  wire [3:0] n_in_ob;
  assign n_in_ob[2:0] = 3'b110;
  ifc_in_bare i_in_ob (n_in_ob);
  wire [3:0] n_in_one;
  in_drv4 u_in_one (n_in_one);
  ifc_in_one i_in_one (n_in_one);
  wire [3:0] n_in_xw;
  assign n_in_xw[1:0] = 2'b10;
  in_xw_drv u_in_xw ();
  ifc_in i_in_xw (n_in_xw);
  // Test: such a port read through a virtual interface only by a case statement
  wire [3:0] n_cport;
  pullup (n_cport[3]);
  pullup (n_cport[2]);
  ifc_cport i_cport (n_cport);
  virtual ifc_cport vi_cport = i_cport;
  // Test: such a port also written through a reference
  wire [1:0] n_xw;
  assign n_xw[1] = 1'b1;
  ifc_xw i_xw (n_xw);
  assign i_xw.d[0] = 1'b0;
  virtual ifc_xw vi_xw = i_xw;
  // Test: a case on such a port with an item of the same floating net matches
  wire [3:0] n_float;
  ifc_port i_float (n_float);
  virtual ifc_port vi_float = i_float;

  // Test: such a case statement on a forced input port of a module, z bits matching no item
  wire [1:0] n_fcase;
  assign n_fcase = 2'b01;
  int fcase_sel;
  fcase u_fcase (
      n_fcase,
      fcase_sel
  );
  initial begin
    force u_fcase.a = 2'bzz;
    #1;
    `checkh(fcase_sel, 9);
  end

  initial begin
    ExtChk chk;
    InChk ichk;
    VifChk vchk0;
    VifChk vchk1;
    int sel_float;
    int sel_ref;
    int sel_vif;
    chk = new(i_ext);
    ichk = new;
    ichk.v = i_in;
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
    `checkh(i_port.is11zz, 1'b1);
    // verilator lint_off CASEWITHX
    case (i_port.d)
      4'b11zz: sel_ref = 1;
      default: sel_ref = 9;
    endcase
    case (vi_cport.d)
      4'b11zz: sel_vif = 1;
      default: sel_vif = 9;
    endcase
    // verilator lint_on CASEWITHX
    `checkh(sel_ref, 1);
    `checkh(sel_vif, 1);
    `checkh(i_in.sel, 1);
    `checkh(in_is11zz, 1'b1);
    `checkh(i_in.d === 4'b11zz, 1'b1);
    `checkh(vi_in.d === 4'b11zz, 1'b1);
    `checkh(ichk.is11zz(), 1'b1);
    `checkh(i_in_hi.d === 4'b11zz, 1'b1);
    `checkh(vi_in_hi.d === 4'b11zz, 1'b1);
    `checkh(i_in_hi.sel, 1);
    `checkh(i_in_sel.sel, 2);
    `checkh(i_in_sel.d === 4'b1110, 1'b1);
    `checkh(i_in_cat.sel, 1);
    `checkh(i_in_cat.d === 4'b11zz, 1'b1);
    `checkh(i_in_out.sel, 2);
    `checkh(i_in_out.d === 4'b1110, 1'b1);
    `checkh(i_in_ob.d === 4'bz110, 1'b1);
    `checkh(i_in_one.sel, 2);
    `checkh(i_in_xw.sel, 2);
    `checkh(i_in_xw.d === 4'b1110, 1'b1);
    `checkh(i_port.is1110, 1'b0);
    `checkh(port_is11zz, 1'b1);
    `checkh(i_port.d === 4'b11zz, 1'b1);
    `checkh(vi_port.d === 4'b11zz, 1'b1);
    `checkh(vi_vport.d === 4'b11zz, 1'b1);
    `checkh(i_port.sel, 1);
    `checkh(i_port.sel_any, 1);
    `checkh(i_port.selz(), 1);
    case (i_float.d)
      n_float: sel_float = 1;
      default: sel_float = 9;
    endcase
    `checkh(sel_float, 1);
    case (vi_float.d)
      n_float: sel_float = 2;
      default: sel_float = 9;
    endcase
    `checkh(sel_float, 2);
    en = 1;
    port_en = 1'b1;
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
    `checkh(i_port.is11zz, 1'b0);
    `checkh(i_in.sel, 2);
    `checkh(in_is11zz, 1'b0);
    `checkh(i_in.d === 4'b11zz, 1'b0);
    `checkh(vi_in.d === 4'b1110, 1'b1);
    `checkh(i_port.is1110, 1'b1);
    `checkh(port_is1110, 1'b1);
    `checkh(i_port.d === 4'b1110, 1'b1);
    `checkh(vi_port.d === 4'b1110, 1'b1);
    `checkh(vi_port.d === 4'b11zz, 1'b0);
    `checkh(vi_vport.d === 4'b1110, 1'b1);
    `checkh(vi_vport.d === 4'b11zz, 1'b0);
    `checkh(i_port.sel, 2);
    `checkh(i_xw.d === 2'b1z, 1'b0);
    `checkh(vi_xw.d[0] === 1'bz, 1'b0);
    `checkh(i_port.sel_any, 9);
    `checkh(i_port.selz(), 9);
    $write("*-* All Finished *-*\n");
    $finish;
  end
  // Test: a pulled input port reads its pull, not its connection's z
  wire [1:0] n_t0;
  wire [1:0] n_t1;
  ifc_in_t0 i_t0 (n_t0);
  ifc_in_t1 i_t1 (n_t1);
  virtual ifc_in_t0 vi_t0 = i_t0;
  virtual ifc_in_t1 vi_t1 = i_t1;
  initial begin
    #1;
    `checkh(vi_t0.d === 2'b00, 1'b1);
    `checkh(vi_t0.d === 2'bzz, 1'b0);
    `checkh(vi_t1.d === 2'b11, 1'b1);
  end

  // Test: an input port connected to a forced net reads the forced value
  wire [1:0] n_fc;
  ifc_in_f i_fc (n_fc);
  virtual ifc_in_f vi_fc = i_fc;
  initial begin
    force n_fc = 2'b10;
    #1;
    `checkh(vi_fc.d === 2'b10, 1'b1);
    `checkh(i_fc.d === 2'b10, 1'b1);
  end

  // Test: other readers of a net connected to such a port keep their values: a case statement
  // with the net itself and with a function call as items, a two-state cast, and a driver
  // reading another bit of the net
  wire [1:0] n_or;
  assign n_or[1] = 1'b1;
  ifc_in_b2 i_or (n_or);
  wire n_bc;
  wire m_bc = bit'(n_bc);
  ifc_in_b1 i_bc (n_bc);
  wire [1:0] n_sr;
  assign n_sr[1] = n_sr[0] === 1'bz;
  ifc_in_b2 i_sr (n_sr);
  // Test: a net read in the index of another's driver, a concatenation of a partly driven net
  // and a driven one, and one of selects of a partly driven net
  wire [1:0] n_ix;
  assign n_ix[1] = 1'b1;
  wire [1:0] o_ix;
  assign o_ix[n_ix[1]] = 1'b1;
  ifc_in_b2 i_ix (n_ix);
  wire [1:0] n_cp;
  assign n_cp[1] = 1'b1;
  wire [1:0] n_cq;
  assign n_cq = 2'b01;
  ifc_in i_cpq ({n_cp, n_cq});
  ifc_in_b2 i_cps ({n_cp[0], n_cp[1]});
  // Test: concatenations of a driven net and an undriven one, or a select of one, either way
  wire [1:0] n_cx;
  assign n_cx = 2'b11;
  wire [1:0] n_cy;
  wire [3:0] n_cy4;
  ifc_in i_cxy ({n_cx, n_cy});
  ifc_in i_cxs ({n_cx, n_cy4[3:2]});
  ifc_in i_cyx ({n_cy, n_cx});
  virtual ifc_in vi_cxy = i_cxy;
  virtual ifc_in vi_cyx = i_cyx;
  // Test: connections of variables outputs drive, whole, selected or a member, and of a variable
  // select and a conditional of a net
  logic [7:0] n_vv;
  in_drvv8 u_vv (n_vv);
  in_pair_t n_vs;
  in_drvs u_vs (n_vs);
  wire [7:0] n_vw;
  in_drv8 u_vw (n_vw);
  int vk = 4;
  logic vsel = 1'b1;
  ifc_in i_vvw (n_vv[3:0]);
  ifc_in i_vvs (n_vv[vk+:4]);
  ifc_in i_vsm (n_vs.hi);
  ifc_in i_vwk (n_vw[vk+:4]);
  ifc_in i_vwc (vsel ? n_vw[7:4] : n_vw[3:0]);
  // Test: a variable an output drives with a z
  logic [3:0] n_vz;
  in_drvvz u_vz (n_vz);
  ifc_in i_vz (n_vz);
  ifc_in_bare i_cxyb ({n_cx, n_cy});
  ifc_in_bare i_cyxb ({n_cy4[1:0], n_cx});
  // Test: a condition, a replication and a select by a variable index of partly driven nets
  wire [3:0] n_pc;
  assign n_pc[3] = 1'b1;
  wire [3:0] n_pm;
  assign n_pm = 4'b0000;
  wire [1:0] n_pr;
  assign n_pr[1] = 1'b1;
  wire [7:0] n_pw;
  assign n_pw[7:6] = 2'b10;
  logic pc_s = 1'b1;
  int pw_k = 4;
  ifc_in_bare i_pcb (pc_s ? n_pc : n_pm);
  ifc_in_bare i_prb ({2{n_pr}});
  ifc_in_bare i_pwb (n_pw[pw_k+:4]);
  // Test: a net an output drives with a value a z may reach, as another instance of its module
  // passes on an undriven net
  wire [3:0] n_pu1;
  wire [3:0] n_po1;
  in_pass u_pp1 (
      n_pu1,
      n_po1
  );
  wire [3:0] n_pu2;
  assign n_pu2[3:2] = 2'b11;
  wire [3:0] n_po2;
  in_pass u_pp2 (
      n_pu2,
      n_po2
  );
  ifc_in_pz i_pp2 (n_po2);
  // Test: a case with a duplicate z item on a port an output drives
  wire [3:0] n_dz;
  in_drv4 u_dz (n_dz);
  ifc_in_dz i_dz (n_dz);
  // Test: a select of a net a z reaches by value from a variable
  logic [3:0] n_zm = 4'b11zz;
  wire [3:0] n_zn;
  assign n_zn = n_zm;
  ifc_in_b2 i_zlo (n_zn[1:0]);
  int or_calls = 0;
  function automatic bit [1:0] or_item();
    ++or_calls;
    return 2'b01;
  endfunction
  initial begin
    int hit;
    #1;
    `checkh(i_or.d === 2'b1z, 1'b1);
    hit = 0;
    case (n_or)
      n_or: hit = 1;
      default: hit = 2;
    endcase
    `checkh(hit, 1);
    case (n_or)
      or_item(): hit = 3;
      default: hit = 4;
    endcase
    `checkh(hit, 4);
    `checkh(or_calls, 1);
    `checkh(i_bc.d === 1'bz, 1'b1);
    `checkh(m_bc === 1'b0, 1'b1);
    `checkh(n_sr[1], 1'b1);
    `checkh(i_sr.d === 2'b1z, 1'b1);
    `checkh(i_ix.d === 2'b1z, 1'b1);
    `checkh(i_cpq.d === 4'b1z01, 1'b1);
    `checkh(i_cps.d === 2'bz1, 1'b1);
    `checkh(i_cxy.d === 4'b11zz, 1'b1);
    `checkh(i_cxy.sel, 1);
    `checkh(vi_cxy.d === 4'b11zz, 1'b1);
    `checkh(i_cxs.d === 4'b11zz, 1'b1);
    `checkh(i_cxs.sel, 1);
    `checkh(i_cyx.d === 4'bzz11, 1'b1);
    `checkh(i_cyx.sel, 9);
    `checkh(vi_cyx.d === 4'bzz11, 1'b1);
    `checkh(i_vvw.sel, 2);
    `checkh(i_vvs.sel, 2);
    `checkh(i_vsm.sel, 2);
    `checkh(i_vwk.sel, 2);
    `checkh(i_vwc.sel, 2);
    `checkh(i_vvw.d, 4'b1110);
    `checkh(i_vz.sel, 1);
    `checkh(i_vz.d === 4'b11zz, 1'b1);
    `checkh(i_cxyb.d === 4'b11zz, 1'b1);
    `checkh(i_pcb.d === 4'b1zzz, 1'b1);
    `checkh(i_prb.d === 4'b1z1z, 1'b1);
    `checkh(i_pwb.d === 4'b10zz, 1'b1);
    `checkh(i_zlo.d === 2'bzz, 1'b1);
    `checkh(i_pp2.sel, 5);
    `checkh(i_pp2.d[3:2] === 2'b11, 1'b1);
    `checkh(i_dz.sel, 3);
    `checkh(i_cyxb.d === 4'bzz11, 1'b1);
  end
endmodule
