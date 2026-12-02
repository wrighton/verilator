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

// Forces of ports whose values come from two-state sources through net ports compile and
// resolve as the forces and drivers give; reads of a forced port agree in every context

// A variable select of a net port
module lg_sel_sink (
    input wire x
);
endmodule

module lg_sel (
    input wire [1:0] d,
    input bit s,
    output wire r
);
  wire f = d[s];
  lg_sel_sink u (f);
  assign r = u.x;
endmodule

// An alias joining a net a net port drives
module lg_alias_sink (
    input wire x
);
endmodule

module lg_alias (
    input wire d,
    output wire r
);
  wire a = d, b;
  alias a = b;
  lg_alias_sink u (b);
  assign r = u.x;
endmodule

// A bitwise operator on net ports into a forced inout
module lg_bitop_sink (
    inout wire x
);
endmodule

module lg_bitop (
    input wire a,
    input wire b,
    output wire r
);
  wire f = a ^ b;
  lg_bitop_sink u (f);
  assign r = f;
endmodule

// A forced inout connected to a net an output drives
module lg_out_sink (
    inout wire p
);
endmodule

module lg_out_drv (
    input bit d,
    output wire q
);
  assign q = d;
endmodule

// Outputs of nested instances
module lg_nest_sink (
    input wire p
);
endmodule

module lg_nest_src (
    input wire p,
    output wire q
);
  assign q = p;
endmodule

module lg_nest_mid (
    inout wire p,
    output wire q
);
  lg_nest_src s (
      p,
      q
  );
endmodule

// A forced port read by its module, by a function of its module and from its parent
module lg_func (
    input wire p,
    output wire iszero,
    output bit funczero
);
  function automatic bit func();
    return p === 1'b0;
  endfunction
  assign iszero = p === 1'b0;
  assign funczero = func();
endmodule

// A function comparing a bit of a forced port selected by its argument
module lg_func_sel (
    inout wire [1:0] q
);
  function automatic bit getz(input bit i);
    return q[i] === 1'bz;
  endfunction
endmodule

// Overlapping drivers of one source, then a permutation, into a forced input
module lg_perm_sink (
    input wire [3:0] p
);
endmodule

module lg_perm (
    inout wire [3:0] io
);
  // verilator lint_off MULTIDRIVEN
  wire [3:0] ovl;
  assign ovl[2:0] = io[2:0];
  assign ovl[3:1] = io[3:1];
  // verilator lint_on MULTIDRIVEN
  wire [3:0] w = {ovl[0], ovl[3:1]};
  lg_perm_sink s (w);
endmodule

// Two nets in a chain from an inout port, read by an input port
module lg_chain_leaf (
    input wire p
);
endmodule

module lg_chain (
    inout wire src
);
  wire mid = src;
  wire fwd = mid;
  lg_chain_leaf u (fwd);
endmodule

// One net from an inout port, and a concatenation with an operator, read by input ports
module lg_hop_leaf (
    input wire p
);
endmodule

module lg_hop (
    inout wire src
);
  wire fwd = src;
  lg_hop_leaf u (fwd);
endmodule

module lg_op_leaf (
    input wire [1:0] p
);
endmodule

module lg_op (
    inout wire [1:0] src
);
  wire [1:0] fwd = {src[1], src[0] & 1'b1};
  lg_op_leaf u (fwd);
endmodule

// Nets of drivers whose enable is not followed, compared with z through a hierarchical
// reference while the inout port they read floats
module lg_xn (
    inout wire io
);
  function automatic logic pass(logic x);
    return x;
  endfunction
  wire ws;
  assign (strong0, strong1) ws = io;
  wire wd;
  assign #1 wd = io;
  wire wf = pass(io);
  wire ca = io;
  wire cb;
  assign #1 cb = ca;
  wire wc = cb;
endmodule

// Nets read from a forced input port, compared with z locally and through a hierarchical
// reference
module lg_fn (
    input wire [1:0] p
);
  wire w = p[1];
  wire t = w;
  wire lz = t === 1'bz;
endmodule

// An input fed by a net driven with a strength, and a member of a variable continuous
// assignments drive, from an inout port that floats
module lg_sk_sink (
    input wire p
);
endmodule

module lg_sk (
    inout wire io
);
  typedef struct packed {
    logic f;
    logic g;
  } lg_sk_t;
  wire w;
  assign (strong0, strong1) w = io;
  lg_sk_sink s (w);
  lg_sk_t st;
  assign st.f = io;
  assign st.g = 1'b0;
  wire m = st.f;
endmodule

// A loop of nets no other driver reaches, read through an input
module lg_cy_sink (
    input wire [1:0] p
);
endmodule

module lg_cy;
  // verilator lint_off UNOPTFLAT
  wire [1:0] a;
  wire [1:0] b;
  assign a = {b[0], b[1]};
  assign b = a;
  // verilator lint_on UNOPTFLAT
  lg_cy_sink s (b);
endmodule

// A wired net all of whose drivers float
module lg_wd (
    input wire a,
    input wire b
);
  wand w;
  assign w = a;
  assign w = b;
endmodule

// Never-z forces of inputs fed through drivers whose enables are not formed: a strength, an
// alias, a member of a variable
module lg_nz_ss (
    input wire [3:0] p
);
endmodule

module lg_nz_sa (
    input wire [3:0] p
);
endmodule

module lg_nz_sm (
    input wire [3:0] p
);
endmodule

module lg_nz (
    inout wire [3:0] io
);
  wire [3:0] sw;
  assign (strong0, strong1) sw = io;
  lg_nz_ss s (sw);
  wire [3:0] aa = io, ab;
  alias aa = ab;
  lg_nz_sa a (ab);
  typedef struct packed {
    logic [3:0] f;
    logic [3:0] g;
  } lg_nz_t;
  lg_nz_t st;
  assign st.f = io;
  assign st.g = 4'b0;
  wire [3:0] mw = st.f;
  lg_nz_sm m (mw);
endmodule

// A wired net with a constant driver, never z, read through a net by an input
module lg_wp_leaf (
    input wire [1:0] x
);
endmodule

module lg_wp (
    inout wire [1:0] p
);
  wand [1:0] a;
  assign a = p;
  assign a = 2'b11;
  wire [1:0] n = a;
  lg_wp_leaf f (n);
endmodule

// Never-z forces of inputs fed by a wired-or net and by gates whose input is a port that floats
module lg_gw_sink (
    input wire [1:0] p
);
endmodule

module lg_gw (
    inout wire [1:0] a,
    inout wire [1:0] b
);
  wor [1:0] w;
  assign w = a;
  assign w = b;
  lg_gw_sink s (w);
  wire [1:0] g;
  bufif1 b0 (g[0], a[0], 1'b1);
  bufif1 b1 (g[1], a[1], 1'b1);
  lg_gw_sink gs (g);
endmodule

// An input connected to an operator's value, read through an input of an instance of it
module lg_opc_leaf (
    input wire [2:0] i
);
endmodule

module lg_opc (
    input wire [2:0] p
);
  lg_opc_leaf u_d (.i(p));
endmodule

// Nets in a loop through a condition, and through a concatenation with a constant bit
module lg_lp (
    input bit sel
);
  // verilator lint_off UNOPTFLAT
  wire la, lb;
  assign la = sel ? 1'b0 : lb;
  assign lb = la;
  wire [2:0] ca, cb;
  assign ca = {cb[1], cb[2], 1'b0};
  assign cb = ca;
  wire [1:0] ea, eb;
  assign ea = {1'b0, eb[0]};
  assign eb = ea;
  // verilator lint_on UNOPTFLAT
endmodule

// A forced port fed through a variable select of a port, and a forced input fed from an inout
// port connected to an interface net
module lg_vs_leaf (
    inout wire x
);
endmodule

module lg_vs (
    inout wire [1:0] p,
    input bit s
);
  wire f = p[s];
  lg_vs_leaf l (f);
endmodule

interface lg_if;
  wire n;
endinterface

module lg_if_leaf (
    input wire x
);
endmodule

module lg_if_mid (
    inout wire p
);
  wire a = p;
  lg_if_leaf f (a);
endmodule

// Instances of one module on single bits of a net, its inout port passed through a net to a
// forced input
module lg_bit_leaf (
    input wire p
);
endmodule

module lg_bit_hop (
    inout wire src
);
  wire first = src;
  lg_bit_leaf leaf (first);
endmodule

// Nets of two drivers each, input ports or local drivers, into forced input ports
module lg_md_leaf (
    input wire [1:0] p
);
endmodule

module lg_md (
    input wire [1:0] a,
    input wire [1:0] b,
    input wire e
);
  wire [1:0] w;
  assign w = a;
  assign w = b;
  wand [1:0] v;
  assign v = a;
  assign v = b;
  wire [1:0] l;
  assign l = e ? 2'b01 : 2'bzz;
  assign l = e ? 2'bzz : 2'b10;
  lg_md_leaf lw (w);
  lg_md_leaf lv (v);
  lg_md_leaf ll (l);
endmodule

module t;
  bit [1:0] sel_d = 2'b01;
  bit sel_s = 1;
  wire sel_r;
  lg_sel sel (
      sel_d,
      sel_s,
      sel_r
  );

  bit alias_d = 0;
  wire alias_r;
  lg_alias aliased (
      alias_d,
      alias_r
  );

  bit bitop_a = 0, bitop_b = 0;
  wire bitop_r;
  lg_bitop bitop (
      bitop_a,
      bitop_b,
      bitop_r
  );

  bit out_d = 0;
  wire out_q;
  lg_out_drv out_drv (
      out_d,
      out_q
  );
  lg_out_sink out_sink (out_q);

  bit str_a = 0, str_b = 1;
  wire str_p = str_a;
  wire str_q;
  assign str_q = str_p;
  assign (weak1, weak0) str_q = str_b;

  bit nest_d = 0;
  wire nest_n = nest_d;
  wire nest_q;
  lg_nest_mid nest (
      nest_n,
      nest_q
  );
  lg_nest_sink nest_sink (nest_q);

  bit func_d = 0;
  wire func_p = func_d;
  wire func_iszero;
  bit func_funczero;
  lg_func func (
      func_p,
      func_iszero,
      func_funczero
  );

  wire [1:0] fsel_q;
  lg_func_sel fsel (fsel_q);

  logic chain_e = 0;
  wire chain_n = chain_e ? 1'b0 : 1'bz;
  lg_chain chain (chain_n);
  wire hop_n = chain_e ? 1'b1 : 1'bz;
  lg_hop hop (hop_n);
  wire [1:0] op_n = chain_e ? 2'b10 : 2'bzz;
  lg_op op (op_n);

  wire xn_n;
  lg_xn xn (xn_n);
  wire sk_n;
  lg_sk sk (sk_n);
  logic nz_e = 1;
  wire [3:0] nz_x = nz_e ? 4'b0101 : 4'bzzzz;
  lg_nz nz (nz_x);
  // verilog_format: off
  `define NZ_IS(v) {nz.s.p === (v), nz.a.p === (v), nz.m.p === (v)}
  // verilog_format: on
  initial begin
    #0.4;
    `checkh(`NZ_IS(4'b0101), 3'b111);
    force nz.s.p = 4'b0011;
    force nz.a.p = 4'b0011;
    force nz.m.p = 4'b0011;
    #0.4;
    `checkh(`NZ_IS(4'b0011), 3'b111);
    release nz.s.p;
    release nz.a.p;
    release nz.m.p;
    #0.4;
    `checkh(`NZ_IS(4'b0101), 3'b111);
    nz_e = 0;
    #0.4;
    `checkh(`NZ_IS(4'bzzzz), 3'b111);
    force nz.s.p = 4'b0011;
    force nz.a.p = 4'b0011;
    force nz.m.p = 4'b0011;
    #0.4;
    `checkh(`NZ_IS(4'b0011), 3'b111);
    release nz.s.p;
    release nz.a.p;
    release nz.m.p;
    #0.4;
    `checkh(`NZ_IS(4'bzzzz), 3'b111);
  end
  bit vs_s = 0;
  logic vs_drive = 1;
  wire [1:0] vs_n = vs_drive ? 2'b10 : 2'bzz;
  lg_vs vs (
      vs_n,
      vs_s
  );
  logic if_d = 0;
  lg_if ifc ();
  assign ifc.n = if_d ? 1'b0 : 1'bz;
  lg_if_mid ifm (ifc.n);
  initial begin
    #0.3;
    `checkh(ifm.f.x === 1'bz, 1'b1);
    force ifm.f.x = 1'b1;
    #0.3;
    `checkh(ifm.f.x, 1'b1);
    release ifm.f.x;
    vs_s = 1;
    #0.3;
    `checkh({vs.f, vs.l.x}, 2'b11);
    force vs.l.x = 1'b0;
    #0.3;
    `checkh(vs.l.x, 1'b0);
    release vs.l.x;
    #0.3;
    `checkh(vs.l.x, 1'b1);
    vs_drive = 0;
    if_d = 1;
    #0.3;
    // The selected bit of a floating port floats; a driven interface net drives the input
    `checkh(vs.f === 1'bz, 1'b1);
    `checkh({ifm.f.x === 1'bz, ifm.f.x}, 2'b00);
  end
  bit lp_sel = 0;
  lg_lp lp (lp_sel);
  initial begin
    #0.3;
    // A loop of nets that nothing else drives keeps its z, bit by bit
    `checkh({lp.la === 1'bz, lp.lb === 1'bz}, 2'b11);
    `checkh({lp.ca[2:1] === 2'bzz, lp.ca[0] === 1'b0}, 2'b11);
    `checkh({lp.ea[0] === 1'bz, lp.eb[0] === 1'bz}, 2'b11);
    lp_sel = 1;
  end
  logic op_en = 0;
  logic op_c = 1;
  wire [2:0] op_a = op_en ? 3'b101 : 3'bzzz;
  wire [2:0] op_b = op_en ? 3'b010 : 3'bzzz;
  lg_opc opc (op_a | op_b);
  lg_opc opc_shl (op_a << 1);
  lg_opc opc_cz (op_c ? 3'bzzz : 3'b000);
  initial begin
    #0.3;
    // An operator gives x, never z, for z operands; a shift moves z bits, a condition passes
    // the z of its operand
    `checkh(opc.u_d.i === 3'bzzz, 1'b0);
    `checkh(opc_shl.u_d.i[2:1] === 2'bzz, 1'b1);
    `checkh(opc_cz.u_d.i === 3'bzzz, 1'b1);
    op_en = 1;
    op_c = 0;
    #0.3;
    `checkh(opc.u_d.i === 3'b111, 1'b1);
    `checkh(opc_shl.u_d.i === 3'b010, 1'b1);
    `checkh(opc_cz.u_d.i === 3'b000, 1'b1);
  end
  logic gw_ea = 1;
  logic gw_eb = 0;
  wire [1:0] gw_a = gw_ea ? 2'b01 : 2'bzz;
  wire [1:0] gw_b = gw_eb ? 2'b10 : 2'bzz;
  lg_gw gw (
      gw_a,
      gw_b
  );
  initial begin
    #0.3;
    `checkh({gw.s.p === 2'b01, gw.gs.p === 2'b01}, 2'b11);
    force gw.s.p = 2'b11;
    force gw.gs.p = 2'b11;
    #0.3;
    `checkh({gw.s.p === 2'b11, gw.gs.p === 2'b11}, 2'b11);
    release gw.s.p;
    release gw.gs.p;
    gw_ea = 0;
    #0.3;
    // A wired-or of floating drivers floats; a gate's floating input drives x
    `checkh({gw.s.p === 2'bzz, gw.gs.p === 2'bzz}, 2'b10);
    gw_eb = 1;
    #0.3;
    `checkh(gw.s.p === 2'b10, 1'b1);
  end
  logic bt_en = 0;
  wire [1:0] bt_n = bt_en ? 2'b01 : 2'bzz;
  lg_bit_hop bt0 (bt_n[0]);
  lg_bit_hop bt1 (bt_n[1]);
  lg_bit_hop bta[1:0] (bt_n);
  initial begin
    #0.3;
    force bt0.leaf.p = 1'b0;
    force bt1.leaf.p = 1'b0;
    force bta[1].leaf.p = 1'b0;
    #0.3;
    release bt0.leaf.p;
    release bt1.leaf.p;
    release bta[1].leaf.p;
    #0.3;
    `checkh({bt1.leaf.p === 1'bz, bt0.leaf.p === 1'bz}, 2'b11);
    `checkh({bta[1].leaf.p === 1'bz, bta[0].leaf.p === 1'bz}, 2'b11);
    bt_en = 1;
    #0.3;
    `checkh({bt1.leaf.p === 1'bz, bt0.leaf.p === 1'bz}, 2'b00);
    `checkh({bta[1].leaf.p === 1'bz, bta[0].leaf.p === 1'bz}, 2'b00);
    `checkh({bt1.leaf.p, bt0.leaf.p, bta[1].leaf.p, bta[0].leaf.p}, 4'b0101);
  end
  logic md_ea = 1;
  logic md_eb = 1;
  logic md_e = 1;
  wire [1:0] md_a = md_ea ? 2'b01 : 2'bzz;
  wire [1:0] md_b = md_eb ? 2'b01 : 2'bzz;
  lg_md md (
      md_a,
      md_b,
      md_e
  );
  // Bits of each forced port that read z
  `define MD_Z(f) {md.lw.p[f] === 1'bz, md.lv.p[f] === 1'bz, md.ll.p[f] === 1'bz}
  initial begin
    #0.2;
    // Driven, no bit reads z, also where the value is 0
    `checkh({`MD_Z(1), `MD_Z(0)}, 6'b000000);
    `checkh({md.lw.p, md.lv.p, md.ll.p}, 6'b010101);
    force md.lw.p = 2'b00;
    force md.lv.p = 2'b00;
    force md.ll.p = 2'b00;
    #0.2;
    // Forced to 0, which is not z, also while the drivers float
    `checkh({`MD_Z(1), `MD_Z(0)}, 6'b000000);
    md_ea = 0;
    md_eb = 0;
    #0.2;
    `checkh({`MD_Z(1), `MD_Z(0)}, 6'b000000);
    release md.lw.p;
    release md.lv.p;
    release md.ll.p;
    md_e = 0;
    #0.2;
    // Released, the nets of floating drivers float
    `checkh({`MD_Z(1), `MD_Z(0)}, 6'b110110);
    `checkh(md.ll.p, 2'b10);
  end
  logic wp_drive = 0;
  wire [1:0] wp_n = wp_drive ? 2'b10 : 2'bzz;
  lg_wp wp (wp_n);
  initial begin
    #0.5;
    `checkh({wp.f.x[1] === 1'bz, wp.f.x[0] !== 1'bz}, 2'b01);
    wp_drive = 1;
    #0.5;
    `checkh({wp.f.x[1] === 1'bz, wp.f.x[0] !== 1'bz}, 2'b01);
  end
  lg_cy cy ();
  initial begin
    #3;
    `checkh({cy.b === 2'bzz, cy.s.p === 2'bzz}, 2'b11);
  end
  wire wd_a, wd_b;
  lg_wd wd (
      wd_a,
      wd_b
  );
  initial begin
    #3;
    `checkh(wd.w === 1'bz, 1'b1);
  end
  initial begin
    #3;
    `checkh({sk.w === 1'bz, sk.s.p === 1'bz, sk.m === 1'bz}, 3'b111);
  end
  initial begin
    #3;
    `checkh({xn.ws === 1'bz, xn.wd === 1'bz, xn.wf === 1'bz, xn.wc === 1'bz}, 4'b1111);
  end

  logic fn_e = 0;
  wire [1:0] fn_p = fn_e ? 2'b11 : 2'bzz;
  lg_fn fn (fn_p);
  initial begin
    #0.2;
    `checkh({fn.t === 1'bz, fn.w === 1'bz, fn.lz}, 3'b111);
    force fn.p = 2'bz1;
    #0.2;
    `checkh({fn.t === 1'bz, fn.w === 1'bz, fn.lz}, 3'b111);
    force fn.p = 2'b01;
    #0.2;
    `checkh({fn.t === 1'bz, fn.w === 1'bz, fn.lz}, 3'b000);
    release fn.p;
    #0.2;
    `checkh({fn.t === 1'bz, fn.w === 1'bz, fn.lz}, 3'b111);
    fn_e = 1;
    #0.2;
    `checkh({fn.t === 1'bz, fn.w === 1'bz, fn.lz, fn.t}, 4'b0001);
  end

  logic perm_e = 1;
  bit [3:0] perm_d = 4'b0001;
  wire [3:0] perm_x = perm_e ? perm_d : 4'bzzzz;
  lg_perm perm (perm_x);

  initial begin
    #1;
    `checkh({sel_r, alias_r, bitop_r, out_q, str_q, nest_sink.p}, 6'b000000);
    `checkh({func_iszero, func_funczero, func.p === 1'b0}, 3'b111);
    `checkh({perm.s.p === 4'b1000, perm.s.p === 4'bzzzz}, 2'b10);
    `checkh({chain.src === 1'bz, chain.fwd === 1'bz, chain.u.p === 1'bz}, 3'b111);
    `checkh({hop.u.p === 1'bz, op.u.p[1] === 1'bz}, 2'b11);
    chain_e = 1;
    force sel.u.x = 1'b1;
    force aliased.u.x = 1'b1;
    force bitop.u.x = 1'b1;
    force out_sink.p = 1'b1;
    force str_p = 1'b1;
    force nest_sink.p = 1'b1;
    force func.p = 1'bz;
    force fsel.q = 2'bz0;
    force perm.s.p = 4'b0010;
    #1;
    `checkh({sel_r, alias_r, bitop_r, out_q, str_q, nest_sink.p}, 6'b111111);
    `checkh({func_iszero, func_funczero, func.p === 1'b0}, 3'b000);
    `checkh({fsel.getz(1'b1), fsel.q[1] === 1'bz, fsel.getz(1'b0)}, 3'b110);
    `checkh({perm.s.p === 4'b0010, perm.s.p === 4'bzzzz}, 2'b10);
    `checkh({chain.src === 1'bz, chain.fwd === 1'bz, chain.u.p === 1'bz}, 3'b000);
    `checkh({hop.u.p === 1'bz, op.u.p[1] === 1'bz, op.u.p[1]}, 3'b001);
    release sel.u.x;
    release aliased.u.x;
    release bitop.u.x;
    release out_sink.p;
    release str_p;
    release nest_sink.p;
    release func.p;
    force fsel.q = 2'b10;
    release perm.s.p;
    perm_e = 0;
    #1;
    `checkh({sel_r, alias_r, bitop_r, out_q, str_q, nest_sink.p}, 6'b000000);
    `checkh({func_iszero, func_funczero, func.p === 1'b0}, 3'b111);
    `checkh({fsel.getz(1'b1), fsel.q[1] === 1'bz}, 2'b00);
    `checkh({perm.s.p === 4'b0000, perm.s.p === 4'bzzzz}, 2'b01);
    sel_s = 0;
    alias_d = 1;
    bitop_b = 1;
    out_d = 1;
    str_a = 1;
    nest_d = 1;
    #1;
    `checkh({sel_r, alias_r, bitop_r, out_q, str_q, nest_sink.p}, 6'b111111);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
