// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define STRINGIFY(x) `"x`"
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The drivers of a port whose omitted kind defaults to a net (IEEE 1800-2023 23.2.2.3) keep their
// strengths as for a port declared as a wire. Each case connects such a port (_k) and a port
// declared as a wire (_w) each to a net of its own, and checks the net and the value the port
// reads, which collapse into one net (IEEE 1800-2023 23.3.3.7), and that they are the same.

module pad_ib_k (
    inout x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_ib_w (
    inout wire x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_ia_k (
    inout x,
    input wire d,
    input wire en,
    output wire seen
);
  assign (weak0, weak1) x = d;
  assign seen = x;
endmodule

module pad_ia_w (
    inout wire x,
    input wire d,
    input wire en,
    output wire seen
);
  assign (weak0, weak1) x = d;
  assign seen = x;
endmodule

module pad_ob_k (
    output x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_ob_w (
    output wire x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_al_k (
    inout x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_al_w (
    inout wire x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_pd_k (
    inout x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_pd_w (
    inout wire x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_cp_k (
    inout x,
    input wire d,
    input wire en,
    output wire seen
);
  pullup (x);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_cp_w (
    inout wire x,
    input wire d,
    input wire en,
    output wire seen
);
  pullup (x);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_su_k (
    inout x,
    input wire d,
    input wire en,
    output wire seen
);
  assign (supply0, supply1) x = d;
  assign seen = x;
endmodule

module pad_su_w (
    inout wire x,
    input wire d,
    input wire en,
    output wire seen
);
  assign (supply0, supply1) x = d;
  assign seen = x;
endmodule

module pad_tw_k (
    inout x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g0 (x, d);
  not (weak0, weak1) g1 (x, !d);
  assign seen = x;
endmodule

module pad_tw_w (
    inout wire x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g0 (x, d);
  not (weak0, weak1) g1 (x, !d);
  assign seen = x;
endmodule

module leaf_lo_k (
    output o,
    input wire d
);
  buf (weak0, weak1) g (o, d);
endmodule

module pad_lo_k (
    output x,
    input wire d,
    input wire en,
    output wire seen
);
  leaf_lo_k l (
      x,
      d
  );
  assign seen = x;
endmodule

module leaf_lo_w (
    output wire o,
    input wire d
);
  buf (weak0, weak1) g (o, d);
endmodule

module pad_lo_w (
    output wire x,
    input wire d,
    input wire en,
    output wire seen
);
  leaf_lo_w l (
      x,
      d
  );
  assign seen = x;
endmodule

module rd_rd_k (
    input wire i,
    output wire o
);
  assign o = i;
endmodule

module pad_rd_k (
    inout x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  wire o0;
  rd_rd_k r (
      x,
      o0
  );
  assign seen = x;
endmodule

module rd_rd_w (
    input wire i,
    output wire o
);
  assign o = i;
endmodule

module pad_rd_w (
    inout wire x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  wire o0;
  rd_rd_w r (
      x,
      o0
  );
  assign seen = x;
endmodule

module leaf_pp_k (
    output o,
    input wire d
);
  buf (weak0, weak1) g (o, d);
endmodule

module pad_pp_k (
    inout x,
    input wire d,
    input wire en,
    output wire seen
);
  leaf_pp_k l (
      x,
      d
  );
  pullup (x);
  assign seen = x;
endmodule

module leaf_pp_w (
    output wire o,
    input wire d
);
  buf (weak0, weak1) g (o, d);
endmodule

module pad_pp_w (
    inout wire x,
    input wire d,
    input wire en,
    output wire seen
);
  leaf_pp_w l (
      x,
      d
  );
  pullup (x);
  assign seen = x;
endmodule

module pad_fz_k (
    inout x,
    input wire d,
    input wire en,
    output wire seen
);
  wire s0;
  assign s0 = en ? 1'b0 : 1'bz;
  assign x = s0;
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_fz_w (
    inout wire x,
    input wire d,
    input wire en,
    output wire seen
);
  wire s0;
  assign s0 = en ? 1'b0 : 1'bz;
  assign x = s0;
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_lt_k (
    inout x,
    input wire d,
    input wire en,
    output wire seen
);
  wire s0;
  assign s0 = en ? 1'b0 : 1'bz;
  assign x = s0;
  buf (weak1, weak0) g (x, d);
  assign seen = x;
endmodule

module pad_lt_w (
    inout wire x,
    input wire d,
    input wire en,
    output wire seen
);
  wire s0;
  assign s0 = en ? 1'b0 : 1'bz;
  assign x = s0;
  buf (weak1, weak0) g (x, d);
  assign seen = x;
endmodule

module pad_lu_k (
    output x,
    input wire d,
    input wire en,
    output wire seen
);
  wire s0;
  assign s0 = en ? 1'b0 : 1'bz;
  assign x = s0;
  buf (weak1, weak0) g (x, d);
  assign seen = x;
endmodule

module pad_lu_w (
    output wire x,
    input wire d,
    input wire en,
    output wire seen
);
  wire s0;
  assign s0 = en ? 1'b0 : 1'bz;
  assign x = s0;
  buf (weak1, weak0) g (x, d);
  assign seen = x;
endmodule

module pad_tr_k (
    inout x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_tr_w (
    inout wire x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_wo_k (
    inout x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_wo_w (
    inout wire x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_wa_k (
    inout x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_wa_w (
    inout wire x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module leaf_hi_k (
    output o,
    input wire d
);
  buf (weak0, weak1) g (o, d);
endmodule
module mid_hi_k (
    output o,
    input wire d
);
  leaf_hi_k l (
      o,
      d
  );
endmodule

module pad_hi_k (
    output x,
    input wire d,
    input wire en,
    output wire seen
);
  mid_hi_k m (
      x,
      d
  );
  assign seen = x;
endmodule

module leaf_hi_w (
    output wire o,
    input wire d
);
  buf (weak0, weak1) g (o, d);
endmodule
module mid_hi_w (
    output wire o,
    input wire d
);
  leaf_hi_w l (
      o,
      d
  );
endmodule

module pad_hi_w (
    output wire x,
    input wire d,
    input wire en,
    output wire seen
);
  mid_hi_w m (
      x,
      d
  );
  assign seen = x;
endmodule

// A stronger driver that may be high impedance, beside a weak gate, stepped through each state
module fz4_k (
    inout x,
    input wire d,
    input wire en
);
  wire s0;
  assign s0 = en ? 1'b0 : 1'bz;
  assign x = s0;
  buf (weak0, weak1) g (x, d);
endmodule
module fz4_w (
    inout wire x,
    input wire d,
    input wire en
);
  wire s0;
  assign s0 = en ? 1'b0 : 1'bz;
  assign x = s0;
  buf (weak0, weak1) g (x, d);
endmodule
// A weak output of an instance and a strong continuous assignment drive an output, against a
// pull. Both kinds report MULTIDRIVEN for the instance's port, which is not under test.
// verilator lint_off MULTIDRIVEN
module mc_leaf_k (
    output x,
    input wire d
);
  buf (weak0, weak1) g (x, d);
endmodule
module mc_k (
    output x,
    input wire d
);
  mc_leaf_k l (
      x,
      d
  );
  assign x = d;
endmodule
module mc_leaf_w (
    output wire x,
    input wire d
);
  buf (weak0, weak1) g (x, d);
endmodule
module mc_w (
    output wire x,
    input wire d
);
  mc_leaf_w l (
      x,
      d
  );
  assign x = d;
endmodule
// verilator lint_on MULTIDRIVEN
`ifdef VERILATOR
// A port read as a non-constant index on the left of a continuous assignment with an effect,
// against a pull; such an index is an extension of Verilator
module ix_k (
    output p,
    input wire d,
    output bit called
);
  wire [1:0] q;
  function automatic bit mark(input bit a);
    called = 1'b1;
    return a;
  endfunction
  assign (weak0, weak1) p = d;
  assign q[p] = mark(d);
endmodule
module ix_w (
    output wire p,
    input wire d,
    output bit called
);
  wire [1:0] q;
  function automatic bit mark(input bit a);
    called = 1'b1;
    return a;
  endfunction
  assign (weak0, weak1) p = d;
  assign q[p] = mark(d);
endmodule
`endif
// Groups of ports keeping their handling, see Tri/Inout in Language Limitations: a weak driver
// of a value with an effect, where the effect is kept
module fx (
    output x,
    input wire d
);
  function automatic bit mark(input bit v);
    t.called = 1'b1;
    return v;
  endfunction
  assign x = 1'b0;
  assign (weak0, weak1) x = mark(d);
endmodule
// The same through a port of an instance, the group keeping its handling
module fb_leaf (
    output x,
    input wire d
);
  function automatic bit mark(input bit v);
    t.called_b = 1'b1;
    return v;
  endfunction
  assign x = 1'b0;
  assign (weak0, weak1) x = mark(d);
endmodule
module fb (
    output x,
    input wire d
);
  fb_leaf l (
      x,
      d
  );
endmodule
// An interface port with no driver of a strength, read by a net of the interface, which a
// module drives from outside
interface nsi (
    input logic [6:0] x
);
  wire [6:0] v;
  assign v = x;
endinterface
module nsd (
    input logic en,
    input logic [6:0] d,
    nsi io
);
  assign io.v = en ? d : 'z;
endmodule
// A port with a constant continuous assignment, also driven by an instance
module cb_leaf (
    output x
);
  assign (weak0, weak1) x = 1'b0;
endmodule
module cb (
    output x
);
  cb_leaf l (x);
  assign x = 1'b0;
endmodule
// A driver of no strength, with an effect, weaker than a supply driver of the port
// verilator lint_off MULTIDRIVEN
module fs (
    output x,
    input wire d
);
  function automatic bit mark(input bit v);
    t.called_s = 1'b1;
    return v;
  endfunction
  assign (supply0, supply1) x = 1'b0;
  assign x = mark(d);
endmodule
// verilator lint_on MULTIDRIVEN
// A weak driver of a value of a system function with an effect, reading a file
module fg (
    output x,
    input wire d,
    input int fd
);
  string line;
  assign x = 1'b0;
  assign (weak0, weak1) x = d ^ 1'($fgets(line, fd));
endmodule
// A port also driven by an instance
module fl_leaf (
    output wire x,
    input wire d
);
  buf (weak0, weak1) g (x, d);
endmodule
module fl (
    output x,
    input wire d
);
  fl_leaf l (
      x,
      d
  );
  assign (pull0, pull1) x = ~d;
endmodule

module t;
  logic a = 1'b0;
  logic d = 1'b1;
  logic en = 1'b0;

  // Test: A weak gate, against a strong driver of the net
  wire p_ib_k;
  wire s_ib_k;
  assign p_ib_k = a;
  pad_ib_k u_ib_k (
      p_ib_k,
      d,
      en,
      s_ib_k
  );
  wire p_ib_w;
  wire s_ib_w;
  assign p_ib_w = a;
  pad_ib_w u_ib_w (
      p_ib_w,
      d,
      en,
      s_ib_w
  );

  // Test: A weak continuous assignment, against a strong driver
  wire p_ia_k;
  wire s_ia_k;
  assign p_ia_k = a;
  pad_ia_k u_ia_k (
      p_ia_k,
      d,
      en,
      s_ia_k
  );
  wire p_ia_w;
  wire s_ia_w;
  assign p_ia_w = a;
  pad_ia_w u_ia_w (
      p_ia_w,
      d,
      en,
      s_ia_w
  );

  // Test: An output, against a pull of the net, which is stronger
  wire p_ob_k;
  wire s_ob_k;
  pulldown (p_ob_k);
  pad_ob_k u_ob_k (
      p_ob_k,
      d,
      en,
      s_ob_k
  );
  wire p_ob_w;
  wire s_ob_w;
  pulldown (p_ob_w);
  pad_ob_w u_ob_w (
      p_ob_w,
      d,
      en,
      s_ob_w
  );

  // Test: Alone, the net takes the value of the weak driver
  wire p_al_k;
  wire s_al_k;
  pad_al_k u_al_k (
      p_al_k,
      d,
      en,
      s_al_k
  );
  wire p_al_w;
  wire s_al_w;
  pad_al_w u_al_w (
      p_al_w,
      d,
      en,
      s_al_w
  );

  // Test: Against a pull of the net, which is stronger
  wire p_pd_k;
  wire s_pd_k;
  pulldown (p_pd_k);
  pad_pd_k u_pd_k (
      p_pd_k,
      d,
      en,
      s_pd_k
  );
  wire p_pd_w;
  wire s_pd_w;
  pulldown (p_pd_w);
  pad_pd_w u_pd_w (
      p_pd_w,
      d,
      en,
      s_pd_w
  );

  // Test: With a pull of its own, which is stronger, against a weak driver
  wire p_cp_k;
  wire s_cp_k;
  assign (weak0, weak1) p_cp_k = en;
  pad_cp_k u_cp_k (
      p_cp_k,
      d,
      en,
      s_cp_k
  );
  wire p_cp_w;
  wire s_cp_w;
  assign (weak0, weak1) p_cp_w = en;
  pad_cp_w u_cp_w (
      p_cp_w,
      d,
      en,
      s_cp_w
  );

  // Test: A supply driver, against a strong driver
  wire p_su_k;
  wire s_su_k;
  assign p_su_k = a;
  pad_su_k u_su_k (
      p_su_k,
      d,
      en,
      s_su_k
  );
  wire p_su_w;
  wire s_su_w;
  assign p_su_w = a;
  pad_su_w u_su_w (
      p_su_w,
      d,
      en,
      s_su_w
  );

  // Test: Two weak drivers, against a strong driver
  wire p_tw_k;
  wire s_tw_k;
  assign p_tw_k = a;
  pad_tw_k u_tw_k (
      p_tw_k,
      d,
      en,
      s_tw_k
  );
  wire p_tw_w;
  wire s_tw_w;
  assign p_tw_w = a;
  pad_tw_w u_tw_w (
      p_tw_w,
      d,
      en,
      s_tw_w
  );

  // Test: An output driven by a weak output of an instance, against a pull
  wire p_lo_k;
  wire s_lo_k;
  pulldown (p_lo_k);
  pad_lo_k u_lo_k (
      p_lo_k,
      d,
      en,
      s_lo_k
  );
  wire p_lo_w;
  wire s_lo_w;
  pulldown (p_lo_w);
  pad_lo_w u_lo_w (
      p_lo_w,
      d,
      en,
      s_lo_w
  );

  // Test: Also read through an input port of an instance, against a strong driver
  wire p_rd_k;
  wire s_rd_k;
  assign p_rd_k = a;
  pad_rd_k u_rd_k (
      p_rd_k,
      d,
      en,
      s_rd_k
  );
  wire p_rd_w;
  wire s_rd_w;
  assign p_rd_w = a;
  pad_rd_w u_rd_w (
      p_rd_w,
      d,
      en,
      s_rd_w
  );

  // Test: Driven by a weak output of an instance, with a pull of its own, against a strong driver
  wire p_pp_k;
  wire s_pp_k;
  assign p_pp_k = a;
  pad_pp_k u_pp_k (
      p_pp_k,
      d,
      en,
      s_pp_k
  );
  wire p_pp_w;
  wire s_pp_w;
  assign p_pp_w = a;
  pad_pp_w u_pp_w (
      p_pp_w,
      d,
      en,
      s_pp_w
  );

  // Test: A stronger driver that may be high impedance, then the weak driver drives
  wire p_fz_k;
  wire s_fz_k;
  pad_fz_k u_fz_k (
      p_fz_k,
      d,
      en,
      s_fz_k
  );
  wire p_fz_w;
  wire s_fz_w;
  pad_fz_w u_fz_w (
      p_fz_w,
      d,
      en,
      s_fz_w
  );

  // Test: The same, the gate driving 1 weak, 0 weak
  wire p_lt_k;
  wire s_lt_k;
  pad_lt_k u_lt_k (
      p_lt_k,
      d,
      en,
      s_lt_k
  );
  wire p_lt_w;
  wire s_lt_w;
  pad_lt_w u_lt_w (
      p_lt_w,
      d,
      en,
      s_lt_w
  );

  // Test: The same, an output
  wire p_lu_k;
  wire s_lu_k;
  pad_lu_k u_lu_k (
      p_lu_k,
      d,
      en,
      s_lu_k
  );
  wire p_lu_w;
  wire s_lu_w;
  pad_lu_w u_lu_w (
      p_lu_w,
      d,
      en,
      s_lu_w
  );

  // Test: Against a strong driver of a tri net
  tri p_tr_k;
  wire s_tr_k;
  assign p_tr_k = a;
  pad_tr_k u_tr_k (
      p_tr_k,
      d,
      en,
      s_tr_k
  );
  tri p_tr_w;
  wire s_tr_w;
  assign p_tr_w = a;
  pad_tr_w u_tr_w (
      p_tr_w,
      d,
      en,
      s_tr_w
  );

  // Test: Builds against a strong driver of a wired-or net, the port keeping today's handling
  wor p_wo_k;
  wire s_wo_k;
  assign p_wo_k = a;
  pad_wo_k u_wo_k (
      p_wo_k,
      d,
      en,
      s_wo_k
  );
  wor p_wo_w;
  wire s_wo_w;
  assign p_wo_w = a;
  pad_wo_w u_wo_w (
      p_wo_w,
      d,
      en,
      s_wo_w
  );

  // Test: Builds against a strong driver of a wired-and net, the port keeping today's handling
  wand p_wa_k;
  wire s_wa_k;
  assign p_wa_k = a;
  pad_wa_k u_wa_k (
      p_wa_k,
      d,
      en,
      s_wa_k
  );
  wand p_wa_w;
  wire s_wa_w;
  assign p_wa_w = a;
  pad_wa_w u_wa_w (
      p_wa_w,
      d,
      en,
      s_wa_w
  );

  // Test: Through ports of instances above, against a pull
  wire p_hi_k;
  wire s_hi_k;
  pullup (p_hi_k);
  pad_hi_k u_hi_k (
      p_hi_k,
      d,
      en,
      s_hi_k
  );
  wire p_hi_w;
  wire s_hi_w;
  pullup (p_hi_w);
  pad_hi_w u_hi_w (
      p_hi_w,
      d,
      en,
      s_hi_w
  );

  // Test: the stronger driver, while high impedance, leaves the weak driver to drive
  logic zd = 1'b1;
  logic zen = 1'b0;
  wire z_k, z_w;
  fz4_k u_z_k (
      z_k,
      zd,
      zen
  );
  fz4_w u_z_w (
      z_w,
      zd,
      zen
  );
  // Test: the strong continuous assignment overrides the weak output of the instance
  logic md = 1'b1;
  wire m_k, m_w;
  mc_k u_m_k (
      m_k,
      md
  );
  mc_w u_m_w (
      m_w,
      md
  );
  pullup (m_k);
  pullup (m_w);
`ifdef VERILATOR
  // Test: the pull overrides the weak driver of a port read as an index
  logic id = 1'b1;
  wire i_k, i_w, ic_k, ic_w;
  ix_k u_i_k (
      i_k,
      id,
      ic_k
  );
  ix_w u_i_w (
      i_w,
      id,
      ic_w
  );
  pulldown (i_k);
  pulldown (i_w);
  initial begin
    #1;
    `checkh({i_k, i_w, ic_k, ic_w}, 4'b0011);
    id = 1'b0;
    #1;
    `checkh({i_k, i_w, ic_k, ic_w}, 4'b0011);
  end
`endif
  initial begin
    #1;
    `checkh({z_k, z_w, m_k, m_w}, 4'b1111);
    zen = 1'b1;
    md = 1'b0;
    #1;
    `checkh({z_k, z_w, m_k, m_w}, 4'b0000);
    zen = 1'b0;
    #1;
    `checkh({z_k, z_w}, 2'b11);
    zd = 1'b0;
    #1;
    `checkh({z_k, z_w}, 2'b00);
  end
  // Test: groups of ports keeping their handling keep the effects of their drivers. Values are
  // checked only where right (see Tri/Inout in Language Limitations): their weak drivers resolve
  // as strong.
  bit called = 1'b0;
  bit called_b = 1'b0;
  bit called_s = 1'b0;
  int wfd, fd, ch;
  wire p_fx, p_fb, p_fg, p_fl, p_cb, p_fs;
  fx u_fx (
      p_fx,
      d
  );
  // Test: a port with no driver of a strength keeps its handling, its value passing to the net
  // of the interface while the module outside drives high impedance
  logic nen = 1'b1;
  logic [6:0] nx = 7'h35;
  nsi u_nsi (nx);
  nsd u_nsd (
      nen,
      nx,
      u_nsi
  );
  initial begin
    #1;
    `checkh(u_nsi.v, 7'h35);
    nx = 7'h4a;
    nen = 1'b0;
    #1;
    `checkh(u_nsi.v, 7'h4a);
  end
  cb u_cb (p_cb);
  pullup (p_cb);
  // Test: a driver with an effect, weaker than a supply driver, keeps its effect
  fs u_fs (
      p_fs,
      d
  );
  // Test: another instance of cb_leaf, on a net of its own, builds. Its port keeps the handling of
  // its declaration's group (see Tri/Inout in Language Limitations), so its value is not checked.
  wire p_cbl;
  cb_leaf u_cbl (p_cbl);
  pulldown (p_cbl);
  fb u_fb (
      p_fb,
      d
  );
  fg u_fg (
      p_fg,
      d,
      fd
  );
  fl u_fl (
      p_fl,
      d
  );
  pullup (p_fl);
  initial begin
    wfd = $fopen({`STRINGIFY(`TEST_OBJ_DIR), "/line.txt"}, "w");
    $fwrite(wfd, "A");
    $fclose(wfd);
    // The weak driver of fg reads the line when the file is opened
    fd = $fopen({`STRINGIFY(`TEST_OBJ_DIR), "/line.txt"}, "r");
  end

  // Not checked against the IEEE value where not yet right for a port declared as a wire
  // either: an output whose weak driver loses to the net outside reads the value of its
  // driver (ob, lo, hi).
  initial begin
    #1;
    `checkh({p_ib_k, s_ib_k}, {p_ib_w, s_ib_w});
    `checkh({p_ib_k, s_ib_k}, 2'b00);
    `checkh({p_ia_k, s_ia_k}, {p_ia_w, s_ia_w});
    `checkh({p_ia_k, s_ia_k}, 2'b00);
    `checkh({p_ob_k, s_ob_k}, {p_ob_w, s_ob_w});
    `checkh({p_al_k, s_al_k}, {p_al_w, s_al_w});
    `checkh({p_al_k, s_al_k}, 2'b11);
    `checkh({p_pd_k, s_pd_k}, {p_pd_w, s_pd_w});
    `checkh({p_pd_k, s_pd_k}, 2'b00);
    `checkh({p_cp_k, s_cp_k}, {p_cp_w, s_cp_w});
    `checkh({p_cp_k, s_cp_k}, 2'b11);
    `checkh({p_su_k, s_su_k}, {p_su_w, s_su_w});
    `checkh({p_su_k, s_su_k}, 2'b11);
    `checkh({p_tw_k, s_tw_k}, {p_tw_w, s_tw_w});
    `checkh({p_tw_k, s_tw_k}, 2'b00);
    `checkh({p_lo_k, s_lo_k}, {p_lo_w, s_lo_w});
    `checkh({p_rd_k, s_rd_k}, {p_rd_w, s_rd_w});
    `checkh({p_rd_k, s_rd_k}, 2'b00);
    `checkh({p_pp_k, s_pp_k}, {p_pp_w, s_pp_w});
    `checkh({p_pp_k, s_pp_k}, 2'b00);
    `checkh({p_fz_k, s_fz_k}, {p_fz_w, s_fz_w});
    `checkh({p_fz_k, s_fz_k}, 2'b11);
    `checkh({p_lt_k, s_lt_k}, {p_lt_w, s_lt_w});
    `checkh({p_lt_k, s_lt_k}, 2'b11);
    `checkh({p_lu_k, s_lu_k}, {p_lu_w, s_lu_w});
    `checkh({p_lu_k, s_lu_k}, 2'b11);
    `checkh({p_tr_k, s_tr_k}, {p_tr_w, s_tr_w});
    `checkh({p_tr_k, s_tr_k}, 2'b00);
    `checkh({p_hi_k, s_hi_k}, {p_hi_w, s_hi_w});
    `checkh({p_hi_k, s_hi_k}, 2'b11);
    `checkh({called, called_b, called_s}, 3'b111);
    // Both drivers of fg drive 0, the read line's length being 1
    `checkh(p_fg, 1'b0);
    ch = $fgetc(fd);
    `checkh(ch, -1);
    $fclose(fd);
    `checkh(p_cb, 1'b0);
    a = 1'b1;
    d = 1'b0;
    en = 1'b1;
    #1;
    `checkh({p_ib_k, s_ib_k}, {p_ib_w, s_ib_w});
    `checkh({p_ib_k, s_ib_k}, 2'b11);
    `checkh({p_ia_k, s_ia_k}, {p_ia_w, s_ia_w});
    `checkh({p_ia_k, s_ia_k}, 2'b11);
    `checkh({p_ob_k, s_ob_k}, {p_ob_w, s_ob_w});
    `checkh({p_ob_k, s_ob_k}, 2'b00);
    `checkh({p_al_k, s_al_k}, {p_al_w, s_al_w});
    `checkh({p_al_k, s_al_k}, 2'b00);
    `checkh({p_pd_k, s_pd_k}, {p_pd_w, s_pd_w});
    `checkh({p_pd_k, s_pd_k}, 2'b00);
    `checkh({p_cp_k, s_cp_k}, {p_cp_w, s_cp_w});
    `checkh({p_cp_k, s_cp_k}, 2'b11);
    `checkh({p_su_k, s_su_k}, {p_su_w, s_su_w});
    `checkh({p_su_k, s_su_k}, 2'b00);
    `checkh({p_tw_k, s_tw_k}, {p_tw_w, s_tw_w});
    `checkh({p_tw_k, s_tw_k}, 2'b11);
    `checkh({p_lo_k, s_lo_k}, {p_lo_w, s_lo_w});
    `checkh({p_lo_k, s_lo_k}, 2'b00);
    `checkh({p_rd_k, s_rd_k}, {p_rd_w, s_rd_w});
    `checkh({p_rd_k, s_rd_k}, 2'b11);
    `checkh({p_pp_k, s_pp_k}, {p_pp_w, s_pp_w});
    `checkh({p_pp_k, s_pp_k}, 2'b11);
    `checkh({p_fz_k, s_fz_k}, {p_fz_w, s_fz_w});
    `checkh({p_fz_k, s_fz_k}, 2'b00);
    `checkh({p_lt_k, s_lt_k}, {p_lt_w, s_lt_w});
    `checkh({p_lt_k, s_lt_k}, 2'b00);
    `checkh({p_lu_k, s_lu_k}, {p_lu_w, s_lu_w});
    `checkh({p_lu_k, s_lu_k}, 2'b00);
    `checkh({p_tr_k, s_tr_k}, {p_tr_w, s_tr_w});
    `checkh({p_tr_k, s_tr_k}, 2'b11);
    `checkh({p_hi_k, s_hi_k}, {p_hi_w, s_hi_w});
    `checkh(p_fl, 1'b1);
    // The strong 0 overrides the pull
    `checkh(p_cb, 1'b0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
