// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module pass_leaf (
    inout wire x
);
endmodule

module pass_alias_leaf (
    input wire p
);
endmodule

module pass_iface_leaf (
    input wire p
);
endmodule

module pass_wired_leaf (
    input wire p
);
endmodule

module pass_fwd_sink (
    input wire p
);
endmodule

// A forced input fed through an alias joining a single driver from a port
module pass_alias (
    inout wire [1:0] src
);
  wire [1:0] a = src, b;
  alias a = b;
  wire fwd = b[0];
  pass_alias_leaf u (fwd);
  initial #1 force u.p = 1'bz;
endmodule

// A forced inout port, forced to z, connected to a net a bitwise operator on a port drives
module pass_bitwise (
    inout wire [1:0] p
);
  wire f = p[0] & 1'b1;
  pass_leaf l (f);
  initial #1 force l.x = 1'bz;
endmodule

// A forced input, forced to z, fed from an inout port connected to an interface net
interface pass_if;
  wire data;
endinterface

module pass_iface_src (
    inout wire src
);
  wire fwd = src;
  pass_iface_leaf u (fwd);
  initial #1 force u.p = 1'bz;
endmodule

// A forced port fed through a variable select of a port, forced from a variable
module pass_varsel (
    inout wire [1:0] p,
    input bit s
);
  bit fv = 1'b1;
  wire f = p[s];
  pass_leaf l (f);
  initial #1 force l.x = fv;
endmodule

// A forced input port, another instance of which a select with a side effect feeds
module pass_sfx_leaf (
    input wire p
);
endmodule

module pass_sfx_hop (
    inout wire src
);
  pass_sfx_leaf leaf (src);
endmodule

module pass_sfx_side (
    inout wire [1:0] src,
    input bit sel
);
  int calls = 0;
  function automatic bit pick(input bit i);
    ++calls;
    return i;
  endfunction
  wire fwd = src[pick(sel)];
  pass_sfx_leaf leaf (fwd);
endmodule

// The same, with a class declared between the select and the instance
module pass_sfx_class_leaf (
    input wire p
);
endmodule

module pass_sfx_class_hop (
    inout wire src
);
  pass_sfx_class_leaf leaf (src);
endmodule

module pass_sfx_class_side (
    inout wire [1:0] src,
    input bit sel
);
  int calls = 0;
  function automatic bit pick(input bit i);
    ++calls;
    return i;
  endfunction
  wire fwd = src[pick(sel)];
  class pass_sfx_cls;
    int x;
  endclass
  pass_sfx_class_leaf leaf (fwd);
endmodule

// A forced port read through a select with a side effect in its index
module pass_side (
    inout wire [1:0] p,
    input bit i
);
  int calls = 0;
  function automatic bit idx(input bit x);
    ++calls;
    return x;
  endfunction
  // verilator lint_off SIDEEFFECT
  wire f = p[idx(i)];
  // verilator lint_on SIDEEFFECT
  initial #1 force p = 2'b11;
endmodule

// A forced inout port connected to a net only an output drives
module pass_out_src (
    input wire src,
    output wire res
);
  assign res = src;
endmodule

module pass_out_sink (
    inout wire n
);
  initial #1 force n = 1'b0;
endmodule

// A forced inout port of an interface, directly or through another interface, connected to a
// net only an output drives
interface pass_out_sink_if (
    inout wire n
);
  initial #1 force n = 1'b0;
endinterface

interface pass_out_relay_if (
    inout wire n
);
  pass_out_sink_if child (n);
endinterface

// A forced inout port of an interface, forced to z through another interface, connected to a
// net a bitwise operator drives
interface pass_zleaf_if (
    inout wire [1:0] p
);
  initial #1 force p = 'z;
endinterface

interface pass_zrelay_if (
    inout wire [1:0] p
);
  pass_zleaf_if child (p);
endinterface

// A forced net driving a net that a driver of another strength also drives
module pass_strength (
    input bit data
);
  tri1 p;
  wire q;
  assign q = p;
  assign (weak0, weak1) q = data;
  initial #1 force p = 1'bz;
endmodule

// A forced input fed through a wired net, forced to z
module pass_wired (
    inout wire src,
    input logic sd
);
  wand a;
  assign a = src;
  assign a = sd;
  wire b = a;
  pass_wired_leaf li (b);
  initial #1 force li.p = 1'bz;
endmodule

// A forced input fed through outputs of nested instances
module pass_fwd_leaf (
    inout wire src,
    output wire o
);
  assign o = src;
endmodule

module pass_fwd_mid (
    inout wire mp,
    output wire mo
);
  pass_fwd_leaf l (
      mp,
      mo
  );
endmodule

// A forced port driving a net a hierarchical reference also drives
module pass_xwrite (
    inout wire p
);
  wire q = p;
  initial #1 force p = 1'b0;
endmodule

module t;
  logic en = 0;
  bit s = 0;
  wire [1:0] n2 = en ? 2'b10 : 2'bzz;
  wire n1 = en ? 1'b1 : 1'bz;

  wire [1:0] alias_n = n2;
  pass_alias alias_i (alias_n);

  wire [1:0] bitwise_n = n2;
  pass_bitwise bitwise (bitwise_n);

  pass_if ifc ();
  assign ifc.data = n1;
  pass_iface_src iface (ifc.data);

  wire [1:0] varsel_n = n2;
  pass_varsel varsel (
      varsel_n,
      s
  );

  wire [1:0] sfx_n = n2;
  pass_sfx_hop sfx_hop (sfx_n[0]);
  pass_sfx_side sfx_side (
      sfx_n,
      s
  );
  initial #1 force sfx_hop.leaf.p = 1'b0;
  wire [1:0] sfxc_n = n2;
  pass_sfx_class_hop sfxc_hop (sfxc_n[0]);
  pass_sfx_class_side sfxc_side (
      sfxc_n,
      s
  );
  initial #1 force sfxc_hop.leaf.p = 1'b0;

  wire [1:0] side_n = n2;
  pass_side side (
      side_n,
      s
  );

  tri1 out_src;
  assign out_src = en ? 1'b0 : 1'bz;
  wire out_dst;
  pass_out_src out_a (
      out_src,
      out_dst
  );
  pass_out_sink out_b (out_dst);
  // Driven from a value that is never z
  bit out_bit = 1'b1;
  wire out_if_dst;
  pass_out_src out_if_a (
      out_bit,
      out_if_dst
  );
  pass_out_sink_if out_if_b (out_if_dst);
  wire out_relay_dst;
  pass_out_src out_relay_a (
      out_bit,
      out_relay_dst
  );
  pass_out_relay_if out_relay_b (out_relay_dst);
  wire [1:0] zrelay_n;
  assign zrelay_n = n2 & 2'b01;
  pass_zrelay_if zrelay (zrelay_n);

  pass_strength strength (s);

  wire wired_n = n1;
  pass_wired wired (
      wired_n,
      s
  );

  wire fwd_n = n1;
  wire fwd_o;
  pass_fwd_mid fwd (
      fwd_n,
      fwd_o
  );
  pass_fwd_sink fwd_leaf (fwd_o);

  wire xwrite_n = n1;
  pass_xwrite xwrite (xwrite_n);
  assign xwrite.q = 1'b1;
  initial #1 force fwd_leaf.p = 1'b0;
endmodule
