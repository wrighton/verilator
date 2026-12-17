// DESCRIPTION: Verilator: Interface net drive-strength resolution
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

interface default_zero;
  wire value;
  assign (weak0, weak1) value = 1'b0;
endinterface

interface default_one;
  wire value;
  assign (weak0, weak1) value = 1'b1;
endinterface

interface packed_defaults;
  wire [9:3] down;
  // verilator lint_off ASCRANGE
  wire [2:16] up;
  // verilator lint_on ASCRANGE
  assign (weak0, weak1) down = 7'h55;
  assign (weak0, weak1) up = 15'h5555;
  modport drive(inout down, up);
endinterface

interface constant_asym_zero;
  wire value;
  assign (weak0, strong1) value = 1'b0;
endinterface

interface constant_asym_one;
  wire value;
  assign (strong0, weak1) value = 1'b1;
endinterface

interface sole_asym;
  bit data;
  wire value;
  assign (weak0, strong1) value = data;
endinterface

interface local_static_zero;
  wire value;
  assign (supply0, weak1) value = 1'b0;
  assign (strong0, strong1) value = 1'b1;
endinterface

interface local_static_one;
  wire value;
  assign (weak0, supply1) value = 1'b1;
  assign (strong0, strong1) value = 1'b0;
endinterface

interface wide_defaults;
  bit local_enable;
  bit [6:0] local_data;
  wire [101:7] value;
  assign (weak0, weak1) value = 95'h555555555555555555555555;
  assign (strong0, strong1) value[73:67] = local_enable ? local_data : 7'bz;
  modport drive(inout value);
endinterface

interface highz_zero;
  bit data;
  wire value;
  assign (weak0, weak1) value = 1'b0;
  assign (highz0, strong1) value = data;
endinterface

interface highz_one;
  bit data;
  wire value;
  assign (weak0, weak1) value = 1'b1;
  assign (strong0, highz1) value = data;
endinterface

`ifdef VERILATOR
interface equal_rank;
  wire value;
  assign (strong0, strong1) value = 1'b0;
endinterface
`endif

module wide_driver (
    wide_defaults.drive p,
    wide_defaults.drive alias_p,
    input bit enable,
    input bit [6:0] data
);
  assign (strong0, strong1) p.value[42:36] = enable ? data : 7'bz;
  assign (supply0, supply1) alias_p.value[91:85] = enable ? ~data : 7'bz;
endmodule

module wide_wrapper (
    wide_defaults.drive p,
    input bit enable,
    input bit [6:0] data
);
  // verilator inline_module
  wide_driver inner (
      p,
      p,
      enable,
      data
  );
endmodule

interface rank_defaults;
  bit local_enable;
  bit local_data;
  wire value;
  assign (weak0, weak1) value = 1'b1;
  assign (strong0, strong1) value = local_enable ? local_data : 1'bz;
  modport drive(inout value);
endinterface

module rank_driver (
    rank_defaults.drive p,
    input bit supply_enable,
    input bit supply_data
);
  assign (pull0, pull1) p.value = 1'b0;
  assign (supply0, supply1) p.value = supply_enable ? supply_data : 1'bz;
endmodule

module packed_driver (
    packed_defaults.drive p,
    input bit enable,
    input bit [2:0] data
);
  assign (strong0, strong1) p.down[7:5] = enable ? data : 3'bzzz;
  assign p.up[5:7] = enable ? data : 3'bzzz;
endmodule

module flat_controls (
    output wire high_value,
    low_value
);
  assign (weak0, weak1) high_value = 1'b0;
  assign high_value = 1'b1;
  assign (weak0, weak1) low_value = 1'b1;
  assign low_value = 1'b0;
endmodule

interface force_defaults;
  bit local_force = 1'b0;
  wire [6:0] value;
  assign (weak0, weak1) value = 7'h2a;
  always @(local_force)
    if (local_force) force value = 7'h4e;
    else release value;
endinterface

module force_driver (
    force_defaults p,
    input bit enable,
    input bit [6:0] data
);
  assign p.value = enable ? data : 7'bz;
endmodule

interface float_defaults;
  bit drive_on = 1'b0;
  bit [6:0] data = 7'h0;
  wire [6:0] value;
  assign (weak0, weak1) value = drive_on ? data : 7'bz;
  modport drive(inout value);
endinterface

interface overlap_defaults;
  bit drive_on = 1'b0;
  // verilator lint_off ASCRANGE
  wire [1:4] value;
  // verilator lint_on ASCRANGE
  assign (weak0, weak1) value = drive_on ? 4'b0000 : 4'bz;
endinterface

module float_forcer (
    float_defaults.drive p,
    input bit force_on
);
  always @(force_on)
    if (force_on) force p.value[4:2] = 3'b011;
    else release p.value[4:2];
endmodule

interface proc_value;
  logic [32:0] value;
endinterface

module upward_writer;
  initial begin
    t.from_below.value = 'z;
    #1;
    t.from_below.value = 33'h0_7777_0001;
  end
endmodule

module self_writer #(
    parameter bit WRITE = 1'b0
);
  proc_value li ();
  if (WRITE) begin : g_write
    initial begin
      li.value = 33'h0_0000_0055;
      self_drive.li.value = 'z;
      #1;
      self_drive.li.value = 33'h1_0000_0404;
    end
  end
endmodule

// A process without declarations, so its statements stay directly in the generate block, unlike
// port_shadow where a declaration wraps the process in an unnamed block.
module mixed_scope (
    proc_value p
);
  bit on = 1'b1;
  if (1) begin : g
    proc_value p ();
    initial begin
      begin : b
        p.value = on ? 33'h1_0000_0006 : 'z;
        #1;
        `checkh(p.value, 33'h1_0000_0006);
      end
      p.value = 33'h0_0000_0009;
      #1;
      `checkh(p.value, 33'h0_0000_0009);
    end
  end
endmodule

// A port written inside and outside a named block of one process, with nothing shadowing it.
module port_write (
    proc_value p
);
  bit on = 1'b1;
  initial begin
    begin : b
      p.value = on ? 33'h1_0000_0003 : 'z;
      #1;
      `checkh(p.value, 33'h1_0000_0003);
    end
    p.value = 33'h0_0000_0005;
    #1;
    `checkh(p.value, 33'h0_0000_0005);
  end
endmodule

module port_shadow (
    proc_value p
);
  if (1) begin : g
    proc_value p ();
    initial begin
      bit [32:0] data;
      data = 33'h1_0000_0006;
      begin : b
        p.value = data[1] ? data : 'z;
        #1;
        `checkh(p.value, 33'h1_0000_0006);
        p.value = data[0] ? data : 'z;
        #1;
        `checkh(p.value === 33'bz, 1'b1);
      end
    end
  end
endmodule

// A pulled net of an interface driven through interface references, strongly by one module
// and weakly by another, which the pull beats
interface pulled_down;
  tri0 [6:0] d;
endinterface
interface pulled_up;
  tri1 [6:0] d;
endinterface
module pull_strong_dn (
    pulled_down i,
    input logic en,
    input logic [6:0] v
);
  assign i.d = en ? v : 7'bz;
endmodule
module pull_weak_dn (
    pulled_down i,
    input logic en,
    input logic [6:0] v
);
  assign (weak0, weak1) i.d = en ? v : 7'bz;
endmodule
module pull_strong_up (
    pulled_up i,
    input logic en,
    input logic [6:0] v
);
  assign i.d = en ? v : 7'bz;
endmodule
module pull_weak_up (
    pulled_up i,
    input logic en,
    input logic [6:0] v
);
  assign (weak0, weak1) i.d = en ? v : 7'bz;
endmodule

// Drivers of the strength of the pull of an interface net, and stronger
module pull_pull_dn (
    pulled_down i,
    input logic en,
    input logic [6:0] v
);
  assign (pull0, pull1) i.d = en ? v : 7'bz;
endmodule
module pull_supply_dn (
    pulled_down i,
    input logic en,
    input logic [6:0] v
);
  assign (supply0, supply1) i.d = en ? v : 7'bz;
endmodule
module pull_pull_up (
    pulled_up i,
    input logic en,
    input logic [6:0] v
);
  assign (pull0, pull1) i.d = en ? v : 7'bz;
endmodule

// A pulled net of an interface with a weak driver in the interface
interface pulled_local;
  tri0 [6:0] d;
  logic en = 1'b0;
  assign (weak0, weak1) d = en ? 7'h55 : 7'bz;
endinterface
module pull_strong_local (
    pulled_local i,
    input logic en,
    input logic [6:0] v
);
  assign i.d = en ? v : 7'bz;
endmodule

// Drivers of the strength of the pull in the interface, alone or beside a stronger one through
// an interface reference, and a driver of a strong 0 and a pull 1
interface pull_driven_local;
  tri1 d;
  assign (pull0, pull1) d = 1'b1;
endinterface
interface pull_driven_both;
  tri1 [6:0] d;
  assign (pull0, pull1) d = 7'h7f;
endinterface
module pull_strong_both (
    pull_driven_both i,
    input logic en,
    input logic [6:0] v
);
  assign i.d = en ? v : 7'bz;
endmodule
module pull_mixed_dn (
    pulled_down i,
    input logic en,
    input logic [6:0] v
);
  assign (strong0, pull1) i.d = en ? v : 7'bz;
endmodule

// Scalar pulled nets of an interface
interface pulled_scalar;
  tri0 d0;
  tri1 d1;
endinterface
module weak_scalar (
    pulled_scalar i,
    input logic en
);
  assign (weak0, weak1) i.d0 = en ? 1'b1 : 1'bz;
  assign (weak0, weak1) i.d1 = en ? 1'b0 : 1'bz;
endmodule


// A pulled net of an interface only driven weakly, and one driven with the strength of its pull
// against it
interface pulled_weak_only;
  tri1 [6:0] d;
endinterface
module weak_only (
    pulled_weak_only i,
    input logic en
);
  assign (weak0, weak1) i.d = en ? 7'h2a : 7'bz;
endmodule
interface pulled_opposed;
  tri0 d;
endinterface
module pull_opposing (
    pulled_opposed i,
    input logic en
);
  assign (pull0, pull1) i.d = en ? 1'b1 : 1'bz;
endmodule

// A pulled net of an interface driven weakly in the interface and through a reference only, and
// a tri1 net driven against its pull with the strength of the pull
interface pulled_weak_inside;
  logic en = 1'b0;
  tri1 [6:0] d;
  assign (weak0, weak1) d = en ? 7'h15 : 7'bz;
endinterface
module weak_inside (
    pulled_weak_inside i,
    input logic en
);
  assign (weak0, weak1) i.d = en ? 7'h2a : 7'bz;
endmodule
interface pulled_opposed1;
  tri1 d;
endinterface
module pull_opposing1 (
    pulled_opposed1 i,
    input logic en
);
  assign (pull0, pull1) i.d = en ? 1'b0 : 1'bz;
endmodule

// Pulled nets of an interface connected to inout ports of instances whose drivers are weaker
// than a pull, or stronger
interface pulled_child;
  tri0 d0;
  tri1 d1;
  tri1 ds;
  tri1 [3:0] dv;
  tri0 dn;
  tri1 [1:0] dw;
  tri1 dsup;
  tri1 dmix;
  wire [3:0] hz;
  tri1 hz_t1;
  tri0 hz_t0;
endinterface
module weak_child (
    inout wire d,
    input logic v,
    input logic en
);
  assign (weak0, weak1) d = en ? v : 1'bz;
endmodule
module uneq_child0 (
    inout wire d,
    input logic v
);
  assign (pull0, weak1) d = v;
endmodule
module uneq_child1 (
    inout wire d,
    input logic v
);
  assign (weak0, strong1) d = v;
endmodule
module weak_child2 (
    inout wire [1:0] d,
    input logic [1:0] v
);
  assign (weak0, weak1) d = v;
endmodule
module weak_out (
    output wire d,
    input logic v
);
  assign (weak0, weak1) d = v;
endmodule
module supply_child (
    inout wire d,
    input logic v
);
  assign (supply0, supply1) d = v;
endmodule
module hz_child #(
    parameter bit HIGHZ1 = 1'b1,
    parameter bit PULL = 1'b0
) (
    inout wire d,
    input logic v
);
  if (HIGHZ1 && PULL) begin : g_ph
    assign (pull0, highz1) d = v;
  end
  else if (HIGHZ1) begin : g_wh
    assign (weak0, highz1) d = v;
  end
  else if (PULL) begin : g_hp
    assign (highz0, pull1) d = v;
  end
  else begin : g_hw
    assign (highz0, weak1) d = v;
  end
endmodule
typedef struct packed {
  logic [1:0] a;
  logic [1:0] b;
} conv_t;
module conv_child #(
    parameter int KIND = 0
) (
    inout wire conv_t d,
    input logic en
);
  if (KIND == 0) begin : g_pw
    assign (pull0, weak1) d = en ? conv_t'(4'b1010) : 'z;
  end
  else if (KIND == 1) begin : g_ws
    assign (weak0, strong1) d = en ? conv_t'(4'b1010) : 'z;
  end
  else if (KIND == 2) begin : g_hw
    assign (highz0, weak1) d = en ? conv_t'(4'b1010) : 'z;
  end
  else begin : g_wh
    assign (weak0, highz1) d = en ? conv_t'(4'b1010) : 'z;
  end
endmodule
module mixed_child (
    inout wire d,
    input logic en_weak,
    input logic en_strong
);
  assign (weak0, weak1) d = en_weak ? 1'b1 : 1'bz;
  assign d = en_strong ? 1'b0 : 1'bz;
endmodule
module sib_net;
  wire s;
endmodule
interface other_targets;
  logic v;
  wor w;
endinterface

module strong_child (
    inout wire d,
    input logic v,
    input logic en
);
  assign d = en ? v : 1'bz;
endmodule

module t;
  default_zero high_override ();
  default_zero idle_zero ();
  default_one low_override ();
  default_one idle_one ();
  default_zero dynamic_zero ();
  default_one dynamic_one ();
  default_zero released_zero ();
  default_one released_one ();
  packed_defaults packed_connected ();
  packed_defaults packed_idle ();
  rank_defaults ranked ();
  rank_defaults ranked_idle ();
  constant_asym_zero asym_zero ();
  constant_asym_one asym_one ();
  sole_asym asym_solo ();
  local_static_zero local_zero ();
  local_static_one local_one ();
  wide_defaults wide ();
  wide_defaults wide_idle ();
  highz_zero hz_zero ();
  highz_one hz_one ();
`ifdef VERILATOR
  // Characterize the existing two-state OR approximation, not normative X resolution.
  equal_rank equal_opposite ();
  assign (strong0, strong1) equal_opposite.value = 1'b1;
`endif
  bit [6:0] wide_data = 0;
  assign (pull0, pull1) asym_zero.value = 1'b1;
  assign (pull0, pull1) asym_one.value = 1'b0;
  bit supply_enable = 0;
  bit supply_data = 0;
  rank_driver rank_drive (
      ranked,
      supply_enable,
      supply_data
  );
  bit changing = 0;
  bit enable = 0;
  bit [2:0] data = 0;
  wide_wrapper wide_drive (
      wide,
      enable,
      wide_data
  );
  wire flat_high;
  wire flat_low;
  assign high_override.value = 1'b1;
  assign low_override.value = 1'b0;
  assign dynamic_zero.value = changing;
  assign dynamic_one.value = changing;
  assign released_zero.value = enable ? changing : 1'bz;
  assign released_one.value = enable ? changing : 1'bz;
  flat_controls flat (
      flat_high,
      flat_low
  );
  packed_driver driver (
      packed_connected,
      enable,
      data
  );

  // A force overrides every driver of the net; release restores the strength-resolved value
  // (IEEE 1800-2023 10.6.2).
  force_defaults forced ();
  force_defaults unforced ();
  bit force_enable = 1'b1;
  bit [6:0] force_data = 7'h15;
  force_driver forced_drive (
      forced,
      force_enable,
      force_data
  );
  force_driver unforced_drive (
      unforced,
      force_enable,
      force_data
  );
  initial begin
    #1;
    `checkh(forced.value, 7'h15);
    `checkh(unforced.value, 7'h15);
    force forced.value = 7'h63;
    #1;
    `checkh(forced.value, 7'h63);
    force_data = 7'h0c;
    #1;
    `checkh(forced.value, 7'h63);
    `checkh(unforced.value, 7'h0c);
    force_enable = 1'b0;
    release forced.value;
    #1;
    `checkh(forced.value, 7'h2a);
    `checkh(unforced.value, 7'h2a);
    force forced.value[4:2] = 3'b101;
    #1;
    `checkh(forced.value, 7'h36);
    force_enable = 1'b1;
    #1;
    `checkh(forced.value, 7'h14);
    release forced.value[4:2];
    #1;
    `checkh(forced.value, 7'h0c);
    forced.local_force = 1'b1;
    #1;
    `checkh(forced.value, 7'h4e);
    `checkh(unforced.value, 7'h0c);
    forced.local_force = 1'b0;
    #1;
    `checkh(forced.value, 7'h0c);
  end

  // Forced bits of a floating net are driven until release.
  float_defaults floating ();
  bit float_force = 1'b0;
  float_forcer float_force_drive (
      floating,
      float_force
  );
  initial begin
    #1;
    `checkh(floating.value, 7'bz);
    force floating.value = 7'h00;
    #1;
    `checkh(floating.value, 7'h00);
    `checkh(floating.value === 7'bz, 1'b0);
    release floating.value;
    #1;
    `checkh(floating.value, 7'bz);
    float_force = 1'b1;
    #1;
    `checkh(floating.value, 7'bzz011zz);
    floating.data = 7'h55;
    floating.drive_on = 1'b1;
    #1;
    `checkh(floating.value, 7'h4d);
    float_force = 1'b0;
    #1;
    `checkh(floating.value, 7'h55);
    floating.drive_on = 1'b0;
    #1;
    `checkh(floating.value, 7'bz);
  end
  float_defaults floating_cat ();
  bit float_other = 1'b0;
  initial begin
    #1;
    force {floating_cat.value[6:5], float_other} = 3'b101;
    #1;
    `checkh(floating_cat.value, 7'b10zzzzz);
    `checkh(float_other, 1'b1);
    release {floating_cat.value[6:5], float_other};
    #1;
    `checkh(floating_cat.value, 7'bz);
  end

  // Overlapping forces and a partial release keep value and enable consistent.
  overlap_defaults overlapped ();
  initial begin
    #1;
    force overlapped.value[1:3] = 3'b101;
    #1;
    `checkh(overlapped.value, 4'b101z);
    force overlapped.value[2:4] = 3'b011;
    #1;
    `checkh(overlapped.value, 4'b1011);
    release overlapped.value[2:3];
    #1;
    `checkh(overlapped.value, 4'b1zz1);
    overlapped.drive_on = 1'b1;
    #1;
    `checkh(overlapped.value, 4'b1001);
    release overlapped.value;
    #1;
    `checkh(overlapped.value, 4'b0000);
  end

  // Assignments of one process inside and outside named blocks form a single driver.
  proc_value proc ();
  initial begin
    bit [32:0] data;
    data = 33'h1_0000_0004;
    begin : outer_block
      begin : inner_block
        proc.value = data[2] ? data : 'z;
        #1;
        `checkh(proc.value, 33'h1_0000_0004);
      end
      proc.value = 33'h2;
      #1;
      `checkh(proc.value, 33'h2);
    end
    begin
      bit [32:0] last;
      last = 33'h0_8000_0001;
      proc.value = last;
    end
    #1;
    `checkh(proc.value, 33'h0_8000_0001);
    t.proc.value = 33'h1_0000_000b;
    #1;
    `checkh(proc.value, 33'h1_0000_000b);
    t.proc.value = 'z;
    #1;
    `checkh(proc.value === 33'bz, 1'b1);
  end

  // The same within a generate block that declares the instance.
  if (1) begin : g_proc
    proc_value gen_proc ();
    initial begin
      bit [32:0] data;
      data = 33'h1_0000_0004;
      begin : first
        gen_proc.value = data[2] ? data : 'z;
      end
      #1;
      `checkh(gen_proc.value, 33'h1_0000_0004);
      gen_proc.value = 33'h2;
      #1;
      `checkh(gen_proc.value, 33'h2);
      g_proc.gen_proc.value = 33'h0_0000_0101;
      #1;
      `checkh(gen_proc.value, 33'h0_0000_0101);
    end
  end

  // A write and reads in a named block agree on the instance they reach when a generate block
  // declares an instance named like an interface port; which one is not checked here.
  proc_value shadowed_port ();
  port_shadow shadow_drive (shadowed_port);
  // The same with writes and reads both inside and outside a named block of one process.
  proc_value mixed_port ();
  mixed_scope mixed_drive (mixed_port);
  // A port with nothing shadowing it, written inside and outside a named block.
  proc_value written_port ();
  port_write port_drive (written_port);

  // A path from the top module, written inside a named block.
  proc_value upward ();
  initial begin
    begin : up_block
      t.upward.value = 'z;
      #1;
      t.upward.value = 33'h1_5555_5555;
    end
    #1;
    `checkh(upward.value, 33'h1_5555_5555);
  end

  // A path from the top module, written from below.
  proc_value from_below ();
  upward_writer upward_drive ();
  initial begin
    #2;
    `checkh(from_below.value, 33'h0_7777_0001);
  end

  // A path through the name of one instance of a module, written in another instance, reaches
  // the named instance only.
  self_writer self_drive ();
  self_writer #(1'b1) other_drive ();
  initial begin
    #2;
    `checkh(self_drive.li.value, 33'h1_0000_0404);
    `checkh(other_drive.li.value, 33'h0_0000_0055);
  end

  // A write and a read in a nested generate block agree on the instance they reach when an
  // enclosing generate block and the module both declare an instance of that name; which one
  // is not checked here.
  default_zero hidden ();
  bit hidden_on = 1'b0;
  if (1) begin : g_inner
    default_zero hidden ();
    if (1) begin : g_deeper
      assign hidden.value = hidden_on ? 1'b1 : 1'bz;
      wire seen = hidden.value;
    end
  end
  initial begin
    for (int i = 0; i < 2; ++i) begin
      hidden_on = i[0];
      #1;
      `checkh(g_inner.g_deeper.seen, hidden_on);
    end
  end

  // Sibling generate blocks each drive their own instance from a nested block.
  bit [1:0] sibling_on = 2'b00;
  for (genvar g = 0; g < 2; ++g) begin : g_sibling
    default_zero sibling ();
    if (1) begin : g_sub
      assign (strong0, strong1) sibling.value = sibling_on[g] ? 1'b1 : 1'bz;
    end
  end
  initial begin
    for (int i = 0; i < 4; ++i) begin
      sibling_on = 2'(i);
      #1;
      `checkh(g_sibling[0].sibling.value, sibling_on[0]);
      `checkh(g_sibling[1].sibling.value, sibling_on[1]);
    end
  end

  // A path starting with a nested generate block reaches the instance in that block, not an
  // outer one of the same path.
  if (1) begin : g_nested
    default_zero inst ();
  end
  bit nested_on = 1'b0;
  if (1) begin : g_holder
    if (1) begin : g_nested
      default_zero inst ();
    end
    assign g_nested.inst.value = nested_on ? 1'b1 : 1'bz;
  end
  initial begin
    #1;
    `checkh(g_nested.inst.value, 1'b0);
    `checkh(g_holder.g_nested.inst.value, 1'b0);
    nested_on = 1'b1;
    #1;
    `checkh(g_nested.inst.value, 1'b0);
    `checkh(g_holder.g_nested.inst.value, 1'b1);
  end

  initial begin
    bit [9:3] expected_down;
    bit [101:7] expected_wide;
    // verilator lint_off ASCRANGE
    bit [2:16] expected_up;
    // verilator lint_on ASCRANGE
    for (int i = 0; i < 16; ++i) begin
      changing = i[0];
      enable = i[1];
      data = 3'(i);
      supply_enable = i[2];
      supply_data = i[3];
      ranked.local_enable = enable;
      ranked.local_data = changing;
      ranked_idle.local_enable = enable;
      ranked_idle.local_data = changing;
      asym_solo.data = changing;
      hz_zero.data = changing;
      hz_one.data = changing;
      wide_data = 7'(i * 13 + 5);
      wide.local_enable = supply_enable;
      wide.local_data = ~wide_data;
      expected_wide = 95'h555555555555555555555555;
      if (supply_enable) expected_wide[73:67] = ~wide_data;
      if (enable) begin
        expected_wide[42:36] = wide_data;
        expected_wide[91:85] = ~wide_data;
      end
      expected_down = 7'h55;
      expected_up = 15'h5555;
      if (enable) begin
        expected_down[7:5] = data;
        expected_up[5:7] = data;
      end
      #1;
      `checkh(flat_high, 1'b1);
      `checkh(flat_low, 1'b0);
      `checkh(high_override.value, 1'b1);
      `checkh(low_override.value, 1'b0);
      `checkh(idle_zero.value, 1'b0);
      `checkh(idle_one.value, 1'b1);
      `checkh(dynamic_zero.value, changing);
      `checkh(dynamic_one.value, changing);
      `checkh(released_zero.value, enable ? changing : 1'b0);
      `checkh(released_one.value, enable ? changing : 1'b1);
      `checkh(packed_connected.down, expected_down);
      `checkh(packed_connected.up, expected_up);
      `checkh(packed_idle.down, 7'h55);
      `checkh(packed_idle.up, 15'h5555);
      `checkh(ranked.value, supply_enable ? supply_data : (enable ? changing : 1'b0));
      `checkh(ranked_idle.value, enable ? changing : 1'b1);
      `checkh(asym_zero.value, 1'b1);
      `checkh(asym_one.value, 1'b0);
      `checkh(asym_solo.value, changing);
      `checkh(local_zero.value, 1'b0);
      `checkh(local_one.value, 1'b1);
      `checkh(hz_zero.value, changing);
      `checkh(hz_one.value, changing);
      `checkh(wide.value, expected_wide);
      `checkh(wide_idle.value, 95'h555555555555555555555555);
`ifdef VERILATOR
      `checkh(equal_opposite.value, 1'b1);
`endif
      #1;
      `checkh(high_override.value, 1'b1);
      `checkh(low_override.value, 1'b0);
      `checkh(packed_connected.down, expected_down);
      `checkh(packed_connected.up, expected_up);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
  // Test: pulled interface nets driven strongly and weakly through interface references
  pulled_down pdn ();
  pulled_up pup ();
  logic pull_se = 1'b0;
  logic pull_we = 1'b0;
  pull_strong_dn u_pull_sdn (
      .i(pdn),
      .en(pull_se),
      .v(7'h2b)
  );
  pull_weak_dn u_pull_wdn (
      .i(pdn),
      .en(pull_we),
      .v(7'h55)
  );
  pull_strong_up u_pull_sup (
      .i(pup),
      .en(pull_se),
      .v(7'h2b)
  );
  pull_weak_up u_pull_wup (
      .i(pup),
      .en(pull_we),
      .v(7'h55)
  );
  initial begin
    #1;
    `checkh(pdn.d, 7'h00);
    `checkh(pup.d, 7'h7f);
    pull_we = 1'b1;
    #1;
    `checkh(pdn.d, 7'h00);
    `checkh(pup.d, 7'h7f);
    pull_se = 1'b1;
    #1;
    `checkh(pdn.d, 7'h2b);
    `checkh(pup.d, 7'h2b);
    pull_we = 1'b0;
    #1;
    `checkh(pdn.d, 7'h2b);
    `checkh(pup.d, 7'h2b);
  end
  // Test: drivers of the strength of the pull of an interface net, agreeing with it, and beaten
  // by a stronger driver
  pulled_down ppdn ();
  pulled_up ppup ();
  logic pp_pe = 1'b0;
  logic pp_se = 1'b0;
  logic [6:0] pp_pv = 7'h00;
  pull_pull_dn u_pp_pdn (
      .i(ppdn),
      .en(pp_pe),
      .v(pp_pv)
  );
  pull_supply_dn u_pp_sdn (
      .i(ppdn),
      .en(pp_se),
      .v(7'h5a)
  );
  pull_pull_up u_pp_pup (
      .i(ppup),
      .en(pp_pe),
      .v(~pp_pv)
  );
  pull_strong_up u_pp_sup (
      .i(ppup),
      .en(pp_se),
      .v(7'h25)
  );
  initial begin
    #1;
    `checkh(ppdn.d, 7'h00);
    `checkh(ppup.d, 7'h7f);
    pp_pe = 1'b1;
    #1;
    `checkh(ppdn.d, 7'h00);
    `checkh(ppup.d, 7'h7f);
    pp_se = 1'b1;
    pp_pv = 7'h33;
    #1;
    `checkh(ppdn.d, 7'h5a);
    `checkh(ppup.d, 7'h25);
    pp_pv = 7'h00;
    #1;
    `checkh(ppdn.d, 7'h5a);
    `checkh(ppup.d, 7'h25);
    pp_pe = 1'b0;
    #1;
    `checkh(ppdn.d, 7'h5a);
    `checkh(ppup.d, 7'h25);
  end
  // Test: a pulled interface net with only weak drivers through interface references, and one
  // with a weak driver in the interface beside a strong one through an interface reference
  pulled_up pwo ();
  logic pwo_e = 1'b0;
  pull_weak_up u_pwo (
      .i(pwo),
      .en(pwo_e),
      .v(7'h2a)
  );
  pulled_local plo ();
  logic plo_se = 1'b0;
  pull_strong_local u_plo (
      .i(plo),
      .en(plo_se),
      .v(7'h31)
  );
  initial begin
    #1;
    `checkh(pwo.d, 7'h7f);
    `checkh(plo.d, 7'h00);
    pwo_e = 1'b1;
    plo.en = 1'b1;
    #1;
    `checkh(pwo.d, 7'h7f);
    `checkh(plo.d, 7'h00);
    plo_se = 1'b1;
    #1;
    `checkh(plo.d, 7'h31);
  end
  // Test: drivers of the strength of the pull in the interface, and of a strong 0 and a pull 1
  pull_driven_local pdl ();
  pull_driven_both pdb ();
  logic pdb_e = 1'b0;
  pull_strong_both u_pdb (
      .i(pdb),
      .en(pdb_e),
      .v(7'h19)
  );
  pulled_down pmx ();
  logic pmx_e = 1'b0;
  pull_mixed_dn u_pmx (
      .i(pmx),
      .en(pmx_e),
      .v(7'h00)
  );
  initial begin
    #1;
    `checkh(pdl.d, 1'b1);
    `checkh(pdb.d, 7'h7f);
    `checkh(pmx.d, 7'h00);
    pdb_e = 1'b1;
    pmx_e = 1'b1;
    #1;
    `checkh(pdb.d, 7'h19);
    `checkh(pmx.d, 7'h00);
  end
  // Test: scalar pulled interface nets driven weakly, also read by other pulled nets, and pulled
  // vector nets driven weakly by this module, read by other pulled nets
  pulled_scalar psc ();
  logic psc_e = 1'b1;
  weak_scalar u_psc (
      .i(psc),
      .en(psc_e)
  );
  tri1 psc_y0;
  assign psc_y0 = psc.d0;
  tri0 psc_y1;
  assign psc_y1 = psc.d1;
  pulled_up pfw_up ();
  pulled_down pfw_dn ();
  assign (weak0, weak1) pfw_up.d = 7'h00;
  assign (weak0, weak1) pfw_dn.d = 7'h7f;
  tri0 [6:0] pfw_y1;
  assign pfw_y1 = pfw_up.d;
  tri1 [2:0] pfw_y0;
  assign pfw_y0 = pfw_dn.d[4:2];
  initial begin
    #1;
    `checkh(psc.d0, 1'b0);
    `checkh(psc.d1, 1'b1);
    `checkh(psc_y0, 1'b0);
    `checkh(psc_y1, 1'b1);
    `checkh(pfw_up.d, 7'h7f);
    `checkh(pfw_y1, 7'h7f);
    `checkh(pfw_dn.d, 7'h00);
    `checkh(pfw_y0, 3'h0);
    psc_e = 1'b0;
    #1;
    `checkh(psc_y0, 1'b0);
    `checkh(psc_y1, 1'b1);
  end
  // Test: a pulled net only driven weakly, and a driver of the strength of the pull against
  // it, which the pull does not beat
  pulled_weak_only pwk ();
  logic pwk_e = 1'b0;
  weak_only u_pwk (
      .i(pwk),
      .en(pwk_e)
  );
  pulled_opposed pop ();
  logic pop_e = 1'b0;
  pull_opposing u_pop (
      .i(pop),
      .en(pop_e)
  );
  initial begin
    #1;
    `checkh(pwk.d, 7'h7f);
    `checkh(pop.d, 1'b0);
    pwk_e = 1'b1;
    pop_e = 1'b1;
    #1;
    `checkh(pwk.d, 7'h7f);
    if (pop.d === 1'b0) `stop;
  end
  // Test: a pulled net driven weakly in its interface and through a reference only, and a tri1
  // net driven against its pull with the strength of the pull, which the pull does not beat
  pulled_weak_inside pwi ();
  logic pwi_e = 1'b0;
  weak_inside u_pwi (
      .i(pwi),
      .en(pwi_e)
  );
  pulled_opposed1 pop1 ();
  logic pop1_e = 1'b0;
  pull_opposing1 u_pop1 (
      .i(pop1),
      .en(pop1_e)
  );
  initial begin
    #1;
    `checkh(pwi.d, 7'h7f);
    `checkh(pop1.d, 1'b1);
    pwi.en = 1'b1;
    pwi_e = 1'b1;
    pop1_e = 1'b1;
    #1;
    `checkh(pwi.d, 7'h7f);
    if (pop1.d === 1'b1) `stop;
  end
  // Test: pulled interface nets connected to inout ports of instances driving them weakly, which
  // the pull beats, or strongly
  pulled_child pch ();
  logic pch_e = 1'b0;
  weak_child u_pch0 (
      .d(pch.d0),
      .v(1'b1),
      .en(pch_e)
  );
  weak_child u_pch1 (
      .d(pch.d1),
      .v(1'b0),
      .en(pch_e)
  );
  strong_child u_pchs (
      .d(pch.ds),
      .v(1'b0),
      .en(pch_e)
  );
  initial begin
    #1;
    `checkh(pch.d0, 1'b0);
    `checkh(pch.d1, 1'b1);
    `checkh(pch.ds, 1'b1);
    pch_e = 1'b1;
    #1;
    `checkh(pch.d0, 1'b0);
    `checkh(pch.d1, 1'b1);
    `checkh(pch.ds, 1'b0);
  end
  // Test: unequal strengths of an instance's port, each value with its own strength, and
  // selects of a pulled interface net connected to ports driving them weakly
  pulled_child puq ();
  uneq_child0 u_puq0 (
      .d(puq.d0),
      .v(1'b1)
  );
  uneq_child1 u_puq1 (
      .d(puq.d1),
      .v(1'b0)
  );
  weak_child2 u_pus (
      .d(puq.dv[1:0]),
      .v(2'b01)
  );
  weak_child u_pub (
      .d(puq.dv[2]),
      .v(1'b0),
      .en(1'b1)
  );
  initial begin
    #1;
    `checkh(puq.d0, 1'b0);
    `checkh(puq.d1, 1'b1);
    `checkh(puq.dv, 4'b1111);
  end
  // Test: weak ports connected to an interface variable, a wired interface net and a net of
  // another instance
  other_targets ot ();
  sib_net u_sib ();
  logic ot_v = 1'b0;
  weak_out u_otv (
      .d(ot.v),
      .v(ot_v)
  );
  weak_out u_otw (
      .d(ot.w),
      .v(ot_v)
  );
  weak_out u_ots (
      .d(u_sib.s),
      .v(ot_v)
  );
  initial begin
    #1;
    `checkh(ot.v, 1'b0);
    `checkh(ot.w, 1'b0);
    `checkh(u_sib.s, 1'b0);
    ot_v = 1'b1;
    #1;
    `checkh(ot.v, 1'b1);
    `checkh(ot.w, 1'b1);
    `checkh(u_sib.s, 1'b1);
  end
  // Test: a port of an instance driving an interface net weakly without high impedance, a whole
  // vector port driving one weakly, and a port driving one with supply strength, which beats the
  // pull
  pulled_child pnt ();
  weak_out u_pnt (
      .d(pnt.dn),
      .v(1'b1)
  );
  weak_child2 u_pnw (
      .d(pnt.dw),
      .v(2'b01)
  );
  supply_child u_pns (
      .d(pnt.dsup),
      .v(1'b0)
  );
  initial begin
    #1;
    `checkh(pnt.dn, 1'b0);
    `checkh(pnt.dw, 2'b11);
    `checkh(pnt.dsup, 1'b0);
  end
  // Test: per-bit selects of a pulled interface vector connected in a generate loop to ports of
  // instances driving them weakly
  pulled_child pgv ();
  logic pgv_e = 1'b0;
  for (genvar g = 0; g < 4; ++g) begin : g_pgv
    weak_child u_pgv (
        .d(pgv.dv[g]),
        .v(1'b0),
        .en(pgv_e)
    );
  end
  initial begin
    #1;
    `checkh(pgv.dv, 4'b1111);
    pgv_e = 1'b1;
    #1;
    `checkh(pgv.dv, 4'b1111);
  end
  // Test: ports of instances driving a value with highz strength drive only the other, with its
  // strength, against a port of the other value's strength and against the pull of the net, of
  // an interface or of this module
  pulled_child phz ();
  hz_child #(1'b1, 1'b0) u_hz0 (
      .d(phz.hz[0]),
      .v(1'b0)
  );
  hz_child #(1'b0, 1'b1) u_hz0b (
      .d(phz.hz[0]),
      .v(1'b1)
  );
  hz_child #(1'b0, 1'b0) u_hz1 (
      .d(phz.hz[1]),
      .v(1'b1)
  );
  uneq_child0 u_hz1b (
      .d(phz.hz[1]),
      .v(1'b0)
  );
  hz_child #(1'b1, 1'b1) u_hz2 (
      .d(phz.hz[2]),
      .v(1'b0)
  );
  weak_out u_hz2b (
      .d(phz.hz[2]),
      .v(1'b1)
  );
  hz_child #(1'b0, 1'b1) u_hz3 (
      .d(phz.hz[3]),
      .v(1'b1)
  );
  weak_out u_hz3b (
      .d(phz.hz[3]),
      .v(1'b0)
  );
  hz_child #(1'b1, 1'b0) u_hzt1 (
      .d(phz.hz_t1),
      .v(1'b0)
  );
  hz_child #(1'b0, 1'b0) u_hzt0 (
      .d(phz.hz_t0),
      .v(1'b1)
  );
  tri1 hz_mod;
  hz_child #(1'b1, 1'b0) u_hzm (
      .d(hz_mod),
      .v(1'b0)
  );
  initial begin
    #1;
    `checkh(hz_mod, 1'b1);
    `checkh(phz.hz, 4'b1001);
    `checkh(phz.hz_t1, 1'b1);
    `checkh(phz.hz_t0, 1'b0);
  end
  // Test: ports of another type than the net of this module they connect to, driving with
  // unequal strengths, against the pull of the net
  logic conv_e = 1'b0;
  tri0 [3:0] conv_pw;
  tri1 [3:0] conv_ws;
  tri0 [3:0] conv_hw;
  tri1 [3:0] conv_wh;
  conv_child #(0) u_conv_pw (
      .d(conv_pw),
      .en(conv_e)
  );
  conv_child #(1) u_conv_ws (
      .d(conv_ws),
      .en(conv_e)
  );
  conv_child #(2) u_conv_hw (
      .d(conv_hw),
      .en(conv_e)
  );
  conv_child #(3) u_conv_wh (
      .d(conv_wh),
      .en(conv_e)
  );
  initial begin
    #1;
    `checkh(conv_pw, 4'b0000);
    `checkh(conv_ws, 4'b1111);
    conv_e = 1'b1;
    #1;
    `checkh(conv_pw, 4'b0000);
    `checkh(conv_ws, 4'b1111);
    `checkh(conv_hw, 4'b0000);
    `checkh(conv_wh, 4'b1111);
  end
  // Test: a port whose drivers drive with different strengths drives with strong strength
  pulled_child pmix ();
  mixed_child u_pmix (
      .d(pmix.dmix),
      .en_weak(1'b0),
      .en_strong(1'b1)
  );
  initial begin
    #1;
    `checkh(pmix.dmix, 1'b0);
  end
endmodule
