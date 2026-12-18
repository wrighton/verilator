// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A forced inout port of an interface, which another module drives through the interface
interface force_iface (
    inout wire [6:0] p
);
  initial force p = 7'h00;
endinterface

module force_iface_driver (
    force_iface i,
    input logic [6:0] d
);
  assign i.p = d;
endmodule

// A forced inout port of an interface, which an output of another module drives through the
// interface
interface force_pin_iface (
    inout wire [6:0] p
);
  initial force p = 7'h00;
endinterface

module force_pin_out (
    output wire [6:0] o
);
  assign o = 7'h2a;
endmodule

module force_pin_driver (
    force_pin_iface i
);
  force_pin_out out (.o(i.p));
endmodule

// A forced inout port of an interface compared with another expression
interface force_cmp_iface (
    inout wire p,
    inout wire q,
    output bit same
);
  initial begin
    force p = 1'bz;
    force q = 1'b0;
    same = p === q;
  end
endinterface

// A forced inout port of an interface compared through a virtual interface
interface force_vif_iface (
    inout wire p
);
  initial force p = 1'bz;
endinterface

module force_vif_reader;
  wire n;
  force_vif_iface i (n);
  virtual force_vif_iface v = i;
  bit is_z;
  initial begin
    is_z = v.p === 1'bz;
    case (v.p)
      1'b0: is_z = 1'b0;
      default: ;
    endcase
  end
endmodule

// A forced inout port of an interface compared in a function, and by a case item that is not
// a constant
interface force_fn_iface (
    inout wire p,
    inout wire q,
    output bit same,
    output bit hit
);
  function automatic bit same_value();
    return p === q;
  endfunction
  initial begin
    force p = 1'bz;
    force q = 1'bz;
    same = same_value();
    case (p)
      q: hit = 1'b1;
      default: hit = 1'b0;
    endcase
  end
endinterface

// A forced inout port of an interface compared by its hierarchical name in a class
class ForceXrefReader;
  function bit is_z();
    return t.item_reader.i.p === 1'bz;
  endfunction
endclass

// A forced inout port of an interface compared through a virtual interface in a class
class ForceVifReader;
  virtual force_vif_iface v;
  function bit is_z();
    return v.p === 1'bz;
  endfunction
endclass

// A forced inout port of an interface used as a case item
module force_item_reader;
  wire n;
  force_vif_iface i (n);
  bit sel;
  bit hit;
  initial begin
    case (sel)
      i.p: hit = 1'b1;
      default: hit = 1'b0;
    endcase
    // And in a concatenation compared with a constant
    case ({i.p, sel})
      2'b00: hit = 1'b1;
      default: hit = 1'b0;
    endcase
    hit = {i.p, sel} === 2'b00;
    hit = ~i.p === 1'b1;
    // And in a case equality that is an item
    case (1'b1)
      (i.p === 1'bz): hit = 1'b1;
      default: hit = 1'b0;
    endcase
    case (i.p) inside
      1'b0: hit = 1'b1;
      default: hit = 1'b0;
    endcase
  end
endmodule

// A forced inout port of an interface read through a virtual interface in a concatenation
module force_vif_concat_reader;
  wire n;
  force_vif_iface i (n);
  virtual force_vif_iface v = i;
  bit sel;
  bit hit;
  initial hit = {v.p, sel} === 2'b00;
endmodule

// A select with a side effect of a module inout port a forced interface inout port joins
module force_sel_joined (
    inout wire [6:0] q
);
  int count = 0;
  function automatic int pick();
    ++count;
    return count % 7;
  endfunction
  force_iface sel_iface (q);
  // verilator lint_off SIDEEFFECT
  wire picked = q[pick()];
  // verilator lint_on SIDEEFFECT
endmodule

module t;
  logic [6:0] raw = 7'h11;
  wire [6:0] sel_net = raw;
  force_sel_joined sel_joined (sel_net);
  force_item_reader item_reader ();
  force_vif_concat_reader vif_concat_reader ();
  wire fn_p;
  wire fn_q;
  bit fn_same;
  bit fn_hit;
  force_fn_iface fn_iface (
      fn_p,
      fn_q,
      fn_same,
      fn_hit
  );
  ForceVifReader vif_class_reader = new;
  ForceXrefReader xref_class_reader = new;
  force_vif_reader vif_reader ();
  wire cmp_p;
  wire cmp_q;
  bit cmp_same;
  force_cmp_iface cmp_iface (
      cmp_p,
      cmp_q,
      cmp_same
  );
  wire [6:0] pin_net;
  force_pin_iface pin_iface (.p(pin_net));
  force_pin_driver pin_driver (.i(pin_iface));
  wire [6:0] net;
  force_iface iface (.p(net));
  force_iface_driver driver (
      .i(iface),
      .d(raw)
  );
endmodule
