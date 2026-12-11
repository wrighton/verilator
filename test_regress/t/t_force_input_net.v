// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// An input net port forced in its module may be one net with the wire it connects to
// (IEEE 1800-2023 23.3.3.1, 23.3.3.7)
module force_input_helper (
    input wire [6:0] p,
    input wire take,
    input wire drop
);
  logic [6:0] rhs = 7'h00;
  always @(posedge take) force p = rhs;
  always @(posedge drop) release p;
endmodule

module force_input_dut (
    input wire [6:0] raw,
    input wire en,
    input wire take,
    input wire drop,
    output wire [6:0] seen
);
  wire [6:0] csr;
  assign csr = en ? raw : 7'bz;
  assign seen = csr;
  force_input_helper h (
      .p(csr),
      .take(take),
      .drop(drop)
  );
endmodule

// Forced with a value of unknown high impedance state
module port_rhs_helper (
    input wire [6:0] p,
    input wire [6:0] q
);
  initial begin
    #1 force p = q;
    #2 release p;
  end
endmodule

module mixed_helper (
    input wire [6:0] p
);
  initial begin
    #1 force p = 7'h00;
    #2 release p;
  end
endmodule

module pull_helper (
    input wire [1:0] p
);
  initial begin
    #1 force p = 2'b00;
    #2 release p;
  end
endmodule

module xref_forced (
    input wire [6:0] p
);
endmodule

module plain_dut;
  logic [6:0] x_raw = 7'h11;
  wire [6:0] x;
  assign x = x_raw;
endmodule
bind plain_dut force_input_helper h (
    .p(x),
    .take(1'b0),
    .drop(1'b0)
);

module xref_driven_helper (
    input wire [6:0] p
);
  initial begin
    #1 force p = 7'h00;
    #2 release p;
  end
endmodule

module xref_driven_mid;
  wire [6:0] n;
  xref_driven_helper h (.p(n));
endmodule

module collapsed_z_helper (
    input wire [6:0] p,
    input bit drive
);
  logic [6:0] rhs;
  always_comb rhs = drive ? 7'h29 : 7'bz;
  initial begin
    #2 force p = rhs;
    #4 release p;
  end
endmodule

module pulled_force_helper (
    input wire [6:0] p,
    input bit take,
    input bit drop
);
  always @(posedge take) force p = 7'h00;
  always @(posedge drop) release p;
endmodule

module sibling_puller (
    inout wire [6:0] p
);
  for (genvar bitno = 0; bitno < 7; ++bitno) begin
    pullup (p[bitno]);
  end
endmodule

module pull_forwarder (
    inout wire [6:0] p
);
  sibling_puller s (.p(p));
endmodule

module kindless_pulled_force_helper (
    p,
    take
);
  input [6:0] p;
  input bit take;
  always @(posedge take) force p = 7'h00;
endmodule

module kindless_sibling_puller (
    p
);
  inout [6:0] p;
  for (genvar bitno = 0; bitno < 7; ++bitno) begin
    pullup (p[bitno]);
  end
endmodule

module kindless_pull_forwarder (
    p
);
  inout [6:0] p;
  kindless_sibling_puller s (.p(p));
endmodule

module bit_puller (
    inout wire p
);
  pullup (p);
endmodule

module selected_pull_force_helper (
    input wire [6:0] p
);
  initial begin
    #2 force p = 7'h00;
    #2 release p;
  end
endmodule

module expression_rhs_helper (
    input wire [6:0] p,
    input bit q
);
  initial begin
    #1 force p = {7{q}};
    #2 release p;
  end
endmodule

// Input ports declared without a net kind, which are nets (IEEE 1800-2023 23.2.2.3), as one
// declared a wire is
module kindless_input (
    input [6:0] p
);
endmodule

module kindless_input_nonansi (
    p
);
  input [6:0] p;
endmodule

module wire_input_nonansi (
    p
);
  input wire [6:0] p;
endmodule

module kindless_input_forcer (
    p
);
  input [6:0] p;
  initial begin
    #1 force p = 7'h2a;
    #1.5 release p;
  end
endmodule

// Input ports declared as variables, which an input port of an instance does not join
module var_input_forcer (
    input [6:0] p
);
  initial begin
    #1 force p = 7'h2a;
    #1.5 release p;
  end
endmodule

module var_input_nonansi (
    p
);
  input [6:0] p;
  logic [6:0] p;
  var_input_forcer c_forcer (.p(p));
endmodule

module var_input (
    input var logic [6:0] p
);
  var_input_forcer c_forcer (.p(p));
endmodule

// A force or release of an input net port in its interface also reaches the net it connects to
interface force_input_if (
    input wire [6:0] p
);
  logic [6:0] rhs = 7'h00;
  bit take = 0, drop = 0;
  initial begin
    wait (take);
    force p = rhs;
    wait (drop);
    release p;
  end
endinterface

// Reads and forces such a port through an interface port
module force_input_if_user (
    force_input_if i,
    output wire [6:0] seen
);
  assign seen = i.p;
  initial begin
    #8 force i.p = 7'h3c;
    #2 release i.p;
  end
endmodule

interface force_input_rhs_if (
    input wire [7:1] p,
    input wire [7:1] q
);
  initial begin
    #1 force p = q;
    #3 release p;
  end
endinterface

interface force_local_if (
    input wire [6:0] p
);
  initial begin
    #1 force p = 7'h00;
    #2 release p;
  end
endinterface

// A force of an input net port to a variable read through a hierarchical reference that
// procedural code writes leaves the port separate from the net it connects to
interface force_xref_bus_if (
    input logic clk
);
  logic valid = 1'b0;
  logic [30:0] addr = 31'h0;
  logic [2:0] prot = 3'h0;
  bit oe = 0;
  logic [6:0] val = 7'h55;
  logic [6:0] data;
  // verilator lint_off ASCRANGE
  logic [1:7] asc = 7'b1011001;
  // verilator lint_on ASCRANGE
  wire [6:0] net_data;
  assign net_data = val;
  always_comb data = {oe ? val[6:3] : 4'bz, val[2:0]};
endinterface

// Forced from a nested interface instance
interface force_xref_wrap_if (
    input logic clk,
    input wire valid,
    input wire [30:0] addr,
    input wire [2:0] prot,
    input wire [6:0] data,
    input wire [3:1] mid,
    // verilator lint_off ASCRANGE
    input wire [2:5] part,
    // verilator lint_on ASCRANGE
    input wire [6:0] from_net
);
  force_xref_bus_if bus (.clk(clk));
  initial begin
    #1;
    force valid = bus.valid;
    force addr = bus.addr;
    force prot = bus.prot;
    force data = bus.data;
    force mid = bus.data[4:2];
    force part = bus.asc[3:6];
    force from_net = bus.net_data;
    #4;
    release valid;
    release addr;
    release prot;
    release data;
    release mid;
    release part;
    release from_net;
  end
endinterface

interface force_xref_src_if;
  bit oe = 1;
  logic [6:0] val = 7'h15;
  logic [6:0] data;
  always_comb data = oe ? val : 7'bz;
  modport mp(input data);
endinterface

module force_xref_leaf;
  bit oe = 1;
  logic [6:0] val = 7'h2b;
  logic [6:0] data;
  logic [6:0] held = 7'h12;
  always_comb data = oe ? val : 7'bz;
  bit drive = 1;
  logic [6:0] task_data;
  task automatic update_task_data();
    task_data = drive ? 7'h19 : 7'bz;
  endtask
  always @(drive) update_task_data();
  initial update_task_data();
endmodule

// Forced from an interface port with a modport, and from a module instance
module force_xref_mod (
    force_xref_src_if.mp s,
    input wire [6:0] data,
    input wire [6:0] leaf_data,
    input wire [6:0] task_data,
    input wire [6:0] from_forced
);
  force_xref_leaf l ();
  initial begin
    #1;
    force data = s.data;
    force leaf_data = l.data;
    force task_data = l.task_data;
    force l.held = 7'h3d;
    force from_forced = l.held;
    #4;
    release data;
    release leaf_data;
    release task_data;
    release from_forced;
  end
endmodule

// Forced through an upward reference, resolving to a different variable in each instance
module force_xref_up_child (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = src.data;
    #4;
    release p;
  end
endmodule

module force_xref_up_zsrc;
  bit oe = 1;
  logic [6:0] data;
  always_comb data = oe ? 7'h26 : 7'bz;
endmodule

module force_xref_up_src;
  logic [6:0] data = 7'h31;
endmodule

module force_xref_up_a (
    input wire [6:0] p
);
  force_xref_up_zsrc src ();
  force_xref_up_child c (.p(p));
endmodule

module force_xref_up_b (
    input wire [6:0] p
);
  force_xref_up_src src ();
  force_xref_up_child c (.p(p));
endmodule

module force_top_child (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = 7'h24;
    #2;
    release p;
  end
endmodule

// A release returns a collapsed port and its net at once to the drivers of the net, here one
// that did not change during the force, also through a port, or to high impedance
module force_rel_drv (
    output wire [6:0] o
);
  logic oe = 1;
  assign o = oe ? 7'h25 : 7'bz;
endmodule

module force_rel_const #(
    parameter logic [6:0] EXP = 7'h00
) (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = 7'h61;
    #2;
    release p;
    `checkh(p, EXP);
  end
endmodule

module force_rel_var #(
    parameter logic [6:0] EXP = 7'h00
) (
    input wire [6:0] p
);
  logic [6:0] val = 7'h52;
  initial begin
    #1;
    force p = val;
    #2;
    release p;
    `checkh(p, EXP);
  end
endmodule

module force_rel_mid #(
    parameter logic [6:0] EXP = 7'h00
) (
    input wire [6:0] p
);
  force_rel_var #(.EXP(EXP)) c (.p(p));
endmodule

// An input port declared without a port kind is a net of the default net type, here a wire,
// so a force of such a port, or of a bound port connected to one, reaches the connected net
module force_kind_child (
    input [6:0] p
);
  logic [6:0] val = 7'h4b;
  initial begin
    #1;
    force p = val;
    #2;
    release p;
  end
endmodule

module force_kind_dut (
    input [6:0] d
);
endmodule

interface force_kind_leaf_if (
    input wire [6:0] p
);
  logic [6:0] val = 7'h4d;
  initial begin
    #1;
    force p = val;
    #2;
    release p;
  end
endinterface

interface force_kind_if (
    input wire [6:0] d
);
  force_kind_leaf_if l (.p(d));
endinterface

bind force_kind_dut force_kind_if h (.*);

// A pull on a sibling port reaches the net through a port declared without a port kind, so a
// force does not collapse with that net
module force_pull_leaf (
    input wire [6:0] p
);
  pullup (p[0]);
endmodule

module force_pull_child (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = 7'h24;
    #2;
    release p;
  end
endmodule

module force_pull_mid (
    input [6:0] p
);
  force_pull_leaf l (.p(p));
  force_pull_child c (.p(p));
endmodule

// verilog_format: off
`default_nettype none
// verilog_format: on
// With no default net type, a variable port is not a net, while a wire port is. That a port
// declared without a port kind is not a net either is Verilator behavior; IEEE 1800-2023
// 22.8 and 23.2.2.3 leave it unspecified.
module force_none_child (
    input [6:0] p,
    input wire [6:0] q,
    input var logic [6:0] r
);
  initial begin
    #1;
    force p = 7'h1d;
    force q = 7'h2e;
    force r = 7'h3f;
  end
endmodule
// verilog_format: off
`default_nettype wire
// verilog_format: on

// A force of an input net port to a tristate net also reaches the net the port connects to,
// here a wire of a nested interface instance that a clocking block drives, selected by a value
// set once, through bound ports declared without a port kind. A force to a local tristate wire
// whose enable procedural code toggles leaves the port separate.
interface force_net_src_if (
    input logic clk
);
  wire [6:0] data;
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface force_net_wrap_if (
    input logic clk,
    input wire [6:0] data,
    input wire [6:0] local_data
);
  force_net_src_if src (.clk(clk));
  bit active = 0;
  bit done = 0;
  logic oe = 0;
  logic [6:0] val = 7'h00;
  wire [6:0] lnet;
  assign lnet = oe ? val : 7'bz;
  assign src.data = active ? 'z : data;
  initial begin
    wait (active);
    force data = src.data;
    force local_data = lnet;
    wait (done);
    release data;
    release local_data;
  end
endinterface

interface force_net_harness_if (
    input logic clk,
    input wire [6:0] data,
    input wire [6:0] local_data
);
  force_net_wrap_if w (
      .clk(clk),
      .data(data),
      .local_data(local_data)
  );
endinterface

module force_net_dut (
    input clk,
    input [6:0] data,
    input [6:0] local_data,
    output logic [6:0] seen
);
  always_ff @(posedge clk) seen <= data;
endmodule

bind force_net_dut force_net_harness_if h (.*);

// Forces of input ports that remain separate from the nets they connect to: to a net with
// pulls, an undriven net, a net driven from an input, a net never driven to high impedance,
// and to the connection of the port itself
module force_sep_child (
    input wire [6:0] p_pull,
    input wire [6:0] p_undriven,
    input wire [6:0] p_input,
    input wire p_cmp,
    input wire [6:0] p_self,
    input wire [6:0] in
);
  logic oe = 0;
  wire [6:0] pulled, undriven, from_input;
  assign pulled = oe ? 7'h11 : 7'bz;
  pullup (pulled[0]);
  pullup (pulled[3]);
  assign from_input = in;
  // High impedance is only compared, never driven
  logic cmp_val = 1'b1;
  wire probe, cmp;
  assign probe = oe ? 1'bz : 1'b0;
  assign cmp = (probe === 1'bz) ? cmp_val : 1'b0;
  initial begin
    #1;
    force p_pull = pulled;
    force p_undriven = undriven;
    force p_input = from_input;
    force p_cmp = cmp;
    force p_self = t.fs_self;
    #2;
    release p_pull;
    release p_undriven;
    release p_input;
    release p_cmp;
    release p_self;
  end
endmodule

module force_self_mid (
    input wire [6:0] q
);
  force_self_child c (.p(q));
endmodule

module force_self_child (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.fs_self2;
    #2;
    release p;
  end
endmodule

// Forces of input ports to tristate nets also driven by an instance output or inout
// connection, driven to high impedance only in parts, or only by a bufif, remain separate
module force_guard_drv (
    output wire [6:0] o
);
  assign o = 7'bz;
endmodule

module force_guard_io (
    inout wire [6:0] io
);
  assign io = 7'bz;
endmodule

module force_guard_out (
    input wire [6:0] p
);
  logic oe = 1;
  wire [6:0] s;
  assign s = oe ? 7'h2c : 7'bz;
  force_guard_drv d (.o(s));
  initial begin
    #1;
    force p = s;
    #2;
    release p;
  end
endmodule

module force_guard_inout (
    input wire [6:0] p
);
  logic oe = 1;
  wire [6:0] s;
  assign s = oe ? 7'h2c : 7'bz;
  force_guard_io d (.io(s));
  initial begin
    #1;
    force p = s;
    #2;
    release p;
  end
endmodule

module force_guard_part (
    input wire [6:0] p
);
  logic oe = 1;
  wire [6:0] s;
  assign s[3:0] = oe ? 4'hc : 4'bz;
  assign s[6:4] = oe ? 3'h2 : 3'bz;
  initial begin
    #1;
    force p = s;
    #2;
    release p;
  end
endmodule

module force_guard_bufif (
    input wire [6:0] p
);
  logic oe = 1;
  logic [6:0] v = 7'h2c;
  wire [6:0] s;
  bufif1 b[6:0] (s, v, oe);
  initial begin
    #1;
    force p = s;
    #2;
    release p;
  end
endmodule

// Forces of input ports to tristate nets: with an enable port connected to a variable or a
// selector of an instance output and a variable port, which procedural code writes, remaining
// separate; and a bufif with a high impedance assignment
interface force_fp_src_if (
    input logic en
);
  logic [6:0] v = 7'h00;
  wire [6:0] data;
  assign data = en ? 7'bz : v;
endinterface

module force_fp_en (
    input wire [6:0] p
);
  logic drv_en = 1;
  force_fp_src_if src (.en(drv_en));
  initial begin
    #1;
    force p = src.data;
    src.v = 7'h3a;
    drv_en = 0;
    #2;
    release p;
  end
endmodule

module force_fp_bufif (
    input wire [6:0] p
);
  logic oe = 1;
  logic [6:0] v = 7'h2c;
  wire [6:0] s;
  bufif1 b[6:0] (s, v, oe);
  assign s = 7'bz;
  initial begin
    #1;
    force p = s;
    #2;
    release p;
  end
endmodule

module force_fp_diag_drv (
    output wire o
);
  assign o = 1'b0;
endmodule

module force_fp_diag (
    input wire [6:0] p,
    input logic sel_in
);
  logic en = 1;
  logic [6:0] v = 7'h00;
  wire lit, out, sel;
  wire [6:0] s;
  assign lit = 1'b0;
  force_fp_diag_drv d (.o(out));
  assign sel = en | lit | out | sel_in;
  assign s = sel ? 7'bz : v;
  initial begin
    #1;
    force p = s;
    v = 7'h47;
    en = 0;
    #2;
    release p;
  end
endmodule

// The same bound interface in two instances of a DUT collapses in each of them
module force_two_dut (
    input clk,
    input [6:0] data,
    input [6:0] local_data,
    output logic [6:0] seen
);
  always_ff @(posedge clk) seen <= data;
endmodule

bind force_two_dut force_net_harness_if h (.*);

// A force value that is itself a forced net keeps the port separate
module force_frhs_child (
    input wire [6:0] p
);
  logic oe = 1;
  logic [6:0] v = 7'h33;
  wire [6:0] s;
  assign s = oe ? v : 7'bz;
  initial begin
    #1;
    force p = s;
  end
endmodule

// Forces of input ports to values that read the connection of the port within the time step
// remain separate, here a tristate net, a selector and variables an always block writes, read
// through hierarchical references, continuous assignments and a function
module force_fb_net (
    input wire [6:0] p
);
  bit off;
  wire [6:0] rhs;
  assign rhs = off ? 7'bz : (t.fb_net ^ 7'h01);
  initial begin
    #1;
    force p = rhs;
    #2;
    release p;
  end
endmodule

module force_fb_sel (
    input wire [6:0] p
);
  bit off;
  wire sel;
  wire [6:0] rhs;
  assign sel = t.fb_sel[0];
  assign rhs = off ? 7'bz : sel ? 7'h52 : 7'h53;
  initial begin
    #1;
    force p = rhs;
    #2;
    release p;
  end
endmodule

module force_fb_var (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.fb_var_rhs;
    #2;
    release p;
  end
endmodule

module force_fb_func (
    input wire [6:0] p
);
  bit off;
  wire [6:0] rhs;
  function automatic logic [6:0] flipped();
    return t.fb_func ^ 7'h01;
  endfunction
  assign rhs = off ? 7'bz : flipped();
  initial begin
    #1;
    force p = rhs;
    #2;
    release p;
  end
endmodule

// Forces of two input ports, each to a variable read from the connection of the other, remain
// separate, as collapsing both would make each force drive the value of the other
module force_fb_cross_a (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.fbx_rb;
    #2;
    release p;
  end
endmodule

module force_fb_cross_b (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.fbx_ra;
    #2;
    release p;
  end
endmodule

package force_cls_pkg;
  virtual class abstract_proxy;
    pure virtual function void set_active();
  endclass
endpackage

// As the bound interface forced from nets above, with the selector of the force value only set
// once, from a method of a class of the interface called through a handle of its base class:
// a variable every write sets to the same constant changes once, so collapsing
interface force_cls_src_if (
    input logic clk
);
  wire [6:0] data;
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface force_cls_wrap_if (
    input logic clk,
    input wire [6:0] data
);
  force_cls_src_if src (.clk(clk));
  bit active = 1'b0;
  int changes;
  class proxy extends force_cls_pkg::abstract_proxy;
    virtual function void set_active();
      active = 1'b1;
    endfunction
    // Class code that waits on the forced port
    task watch();
      forever begin
        @(data);
        ++changes;
      end
    endtask
  endclass
  proxy m_proxy = new;
  assign src.data = active ? 'z : data;
  initial begin
    wait (active === 1'b1);
    force data = src.data;
  end
endinterface

interface force_cls_harness_if (
    input logic clk,
    input wire [6:0] data
);
  force_cls_wrap_if w (
      .clk(clk),
      .data(data)
  );
endinterface

module force_cls_dut (
    input clk,
    input [6:0] data,
    output logic [6:0] seen
);
  always_ff @(posedge clk) seen <= data;
endmodule

bind force_cls_dut force_cls_harness_if h (.*);

class force_cls_component;
  function void build(force_cls_pkg::abstract_proxy proxy);
    proxy.set_active();
  endfunction
endclass

// A selector class code sets and clears as the connection of the forced port changes keeps the
// port separate
interface force_tog_if;
  bit sel;
  bit off;
  wire [6:0] rhs;
  class toggler;
    function void set();
      sel = 1'b1;
    endfunction
    function void clear();
      sel = 1'b0;
    endfunction
  endclass
  toggler m_tog = new;
  assign rhs = off ? 7'bz : sel ? 7'h11 : 7'h22;
endinterface

module force_tog_child (
    input wire [6:0] p
);
  force_tog_if src ();
  always @(t.ftg_net) begin
    if (t.ftg_net == 7'h11) src.m_tog.clear();
    else src.m_tog.set();
  end
  initial begin
    #1;
    force p = src.rhs;
    #2;
    release p;
  end
endmodule

// Forces of input ports to variables read from their connection through a virtual interface,
// or from a net another force or release of which follows the connection, remain separate
interface force_vif_if (
    input wire [6:0] p
);
  logic [6:0] r;
  always_comb r = p;
endinterface

module force_fb_vif (
    input wire [6:0] p
);
  initial begin
    #2;
    force p = t.fv_rhs;
    #2;
    release p;
  end
endmodule

module force_fb_activation (
    input wire [6:0] p
);
  initial begin
    #2;
    force p = t.fa_rhs;
    #2;
    release p;
  end
endmodule

// A force of an input port to an input port of its module left open in another instance
module force_open_child (
    input wire [6:0] p,
    input wire [6:0] q
);
  initial begin
    #1;
    force p = q;
    #2;
    release p;
  end
endmodule

// Forces of input ports remain separate where the force value reads the connection through
// the output of an instance, an input port connected to it, a process waiting on it, an input of
// a clocking block sampling it, a DPI export, the port of another instance, or class code run by
// it calling an interface task, or a process on edges of a clock that does not depend on the
// connection
module force_cv_child (
    input wire [6:0] i,
    output wire [6:0] o
);
  assign o = i ^ 7'h01;
endmodule

// Each case its own module, by its parameter
module force_cv_leaf #(
    parameter int CASE = 0
) (
    input wire [6:0] p
);
  logic [6:0] rhs;
  bit zoff;
  wire [6:0] rhs_net;
  bit go;
  assign rhs_net = zoff ? 'z : rhs;
  initial begin
    #1;
    if (go) force p = rhs_net;
    #2;
    if (go) release p;
  end
endmodule

module force_cv_inputs (
    input wire [6:0] p,
    input wire [6:0] q
);
  bit zoff;
  wire [6:0] qn;
  assign qn = zoff ? 'z : q;
  initial begin
    #1;
    force p = qn;
    #2;
    release p;
  end
endmodule

interface force_cv_task_if (
    input wire [6:0] bus
);
  logic [6:0] x = 7'h11;
  task automatic set(input logic [6:0] v);
    x = v;
  endtask
endinterface

class force_cv_runner;
  virtual force_cv_task_if vif;
  task run();
    forever begin
      @(vif.bus);
      vif.set(vif.bus ^ 7'h01);
    end
  endtask
endclass

// A force of an input port to a net a clocking block drives collapses where the clock of the
// block comes, through port connections, from a generator in an interface whose delays vary at
// run time, selected by values class code writes: the clock does not depend on the forced nets.
// Class code monitors the forced net through another clocking block.
interface force_gen_clk_if (
    output wire clk
);
  bit free_running_clk;
  int high = 4, low = 6;
  bit clk_en;
  logic park;
  // The delays are known only at run time, which ZERODLY reports
  // verilator lint_off ZERODLY
  always @(high, low) begin
    free_running_clk = 1'b0;
    forever begin
      #(high) free_running_clk = 1'b1;
      #(low) free_running_clk = 1'b0;
    end
  end
  // verilator lint_on ZERODLY
  function void configure(int h, int l, logic p);
    high = h;
    low = l;
    park = p;
  endfunction
  assign clk = (clk_en == 1) ? free_running_clk : park;
endinterface

class force_gen_driver;
  virtual force_gen_clk_if vif;
  task run();
    vif.configure(5, 5, 1'b0);
    vif.clk_en = 1'b1;
  endtask
endclass

interface force_gen_bus_if (
    input logic aclk,
    input wire [6:0] mon
);
  wire [6:0] data;
  clocking drv_cb @(posedge aclk);
    output data;
  endclocking
  clocking mon_cb @(posedge aclk);
    input mon;
  endclocking
endinterface

class force_gen_monitor;
  virtual force_gen_bus_if vif;
  int seen;
  task run();
    forever begin
      @(vif.mon_cb);
      if (vif.mon_cb.mon == 7'h5a) ++seen;
    end
  endtask
endclass

interface force_gen_wrap_if (
    input logic clk,
    input wire [6:0] data
);
  force_gen_bus_if bus (
      .aclk(clk),
      .mon(data)
  );
  bit active = 1'b0;
  assign bus.data = active ? 'z : data;
  initial begin
    wait (active === 1'b1);
    force data = bus.data;
  end
endinterface

module force_gen_dut (
    input clk,
    input [6:0] data,
    output logic [6:0] seen
);
  always_ff @(posedge clk) seen <= data;
endmodule

bind force_gen_dut force_gen_wrap_if h (.*);

// A force of an input port to a net collapses although another instance of a reader of the
// connection of the port reads that net: ports collapse as connected, not by declaration
module force_rd_reader (
    input wire [6:0] p,
    output wire [6:0] q
);
  assign q = p;
endmodule

module force_rd_forcer (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.rd_b;
    #3;
    release p;
  end
endmodule

// A force value reading the forced port of another instance of the module, rather than the port
// itself, keeps the port separate
module force_xinst_child (
    input wire [6:0] p
);
  bit go, off;
  wire [6:0] rhs;
  assign rhs = off ? 7'bz : (t.xi1.p + 7'h01);
  initial begin
    #1;
    if (go) force p = rhs;
    #2;
    if (go) release p;
  end
endmodule

// A force of an input port of an instance within a module to a net a clocking block drives, on a
// clock made from the net connected to that module, remains separate
module force_chain_leaf (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.ch_src.data;
    #3;
    release p;
  end
endmodule

module force_chain_mid (
    input wire [6:0] i
);
  force_chain_leaf leaf (.p(i));
endmodule

interface force_chain_src_if (
    input logic clk
);
  wire [6:0] data;
  clocking cb @(edge clk);
    output data;
  endclocking
endinterface

// A force of an input port to a net a delayed continuous assignment drives from fixed values
// collapses
module force_dly_child (
    input wire [6:0] p
);
  wire [6:0] rhs;
  bit gate;
  logic [6:0] data = 7'h35;
  assign #1 rhs = gate ? 7'bz : data;
  initial begin
    #2;
    force p = rhs;
    #4;
    release p;
  end
endmodule

// Forces of two input ports to nets clocking blocks drive, each on a clock made from the
// connection of the other port, remain separate
interface force_cross_src_if #(
    parameter int ID = 0
) (
    input logic clk
);
  wire [6:0] d;
  clocking cb @(edge clk);
    output d;
  endclocking
endinterface

module force_cross_a (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.cr_s1.d;
    #3;
    release p;
  end
endmodule

module force_cross_b (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.cr_s2.d;
    #3;
    release p;
  end
endmodule

// A force of an input port to a net selected by a net driven by a constant, which a force of
// another input port connected to it also drives, remains separate
module force_cfix_other (
    input wire q
);
  logic r = 1'b0;
  always @(t.cf_bus) r = ~t.cf_bus[0];
  initial #1 force q = r;
endmodule

module force_cfix_child (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.cf_rhs;
    #3;
    release p;
  end
endmodule

// Forces of two input ports, each to the connection of the other, remain separate
module force_mutual_a (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.mu_n1;
    #3;
    release p;
  end
endmodule

module force_mutual_b (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.mu_n0;
    #3;
    release p;
  end
endmodule

// Writers of a force value count in every instance of its declaration: two parameterizations of
// a wrapper share an inner interface, so the force value of each has a writer reading the port
// of the other, and both remain separate
interface force_clone_src_if (
    input logic clk
);
  wire [6:0] data;
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface force_clone_wrap_if #(
    parameter int ID = 0
) (
    input logic clk,
    input wire [6:0] data
);
  force_clone_src_if src (.clk(clk));
  bit active = 1'b0;
  assign src.data = active ? 'z : data;
  initial begin
    wait (active === 1'b1);
    force data = src.data;
  end
endinterface

module t (
    input wire [6:0] tw,
    input [6:0] ti
);
  logic [6:0] raw0 = 7'h11, raw1 = 7'h22;
  logic en0 = 1, en1 = 1, take0 = 0, take1 = 0, drop0 = 0, drop1 = 0;
  wire [6:0] seen0, seen1;
  force_input_dut d0 (
      .raw(raw0),
      .en(en0),
      .take(take0),
      .drop(drop0),
      .seen(seen0)
  );
  force_input_dut d1 (
      .raw(raw1),
      .en(en1),
      .take(take1),
      .drop(drop1),
      .seen(seen1)
  );
  initial begin
    #1;
    `checkh(seen0, 7'h11);
    `checkh(d0.h.p, 7'h11);
    `checkh(seen1, 7'h22);
    d1.h.rhs = 7'h66;
    take0 = 1;
    take1 = 1;
    #1;
    `checkh(seen0, 7'h00);
    `checkh(d0.csr, 7'h00);
    `checkh(d0.h.p, 7'h00);
    `checkh(seen1, 7'h66);
    en0 = 0;
    #1;
    `checkh(d0.csr === 7'bz, 1'b0);
    `checkh(d0.h.p === 7'bz, 1'b0);
    d0.h.rhs = 7'h5a;
    d1.h.rhs = 7'h77;
    #1;
    `checkh(seen0, 7'h5a);
    `checkh(seen1, 7'h77);
    d0.h.rhs = 7'h25;
    raw0 = 7'h33;
    #1;
    `checkh(seen0, 7'h25);
    drop0 = 1;
    #1;
    `checkh(d0.csr === 7'bz, 1'b1);
    `checkh(d0.h.p === 7'bz, 1'b1);
    en0 = 1;
    #1;
    `checkh(seen0, 7'h33);
    `checkh(d0.h.p, 7'h33);
    raw1 = 7'h44;
    release d1.csr;
    #1;
    `checkh(seen1, 7'h44);
    force d0.csr = 7'h0f;
    #1;
    `checkh(d0.h.p, 7'h0f);
    release d0.h.p;
    #1;
    `checkh(d0.csr, 7'h33);
  end

  // A bound instance forces a wire with an ordinary driver
  plain_dut pd ();
  initial begin
    #1;
    force pd.h.p = 7'h5a;
    #1;
    `checkh(pd.x, 7'h5a);
    release pd.h.p;
    #1;
    `checkh(pd.x, 7'h11);
  end

  // Such a port, a port written by another module, a port forced from another module with
  // other than a constant, a port connected to a pulled net, and a port with a connection
  // other than a whole wire in another instance, each stay a port of their own
  wire [6:0] qx, wx, mx;
  assign qx = 7'h21;
  assign mx = 7'h23;
  logic [13:0] mixed_raw = 14'h1234;
  wire [13:0] mixed_wide;
  assign mixed_wide = mixed_raw;
  port_rhs_helper hq (
      .p(qx),
      .q(7'h3c)
  );
  mixed_helper hw (.p(wx));
  assign hw.p = 7'h22;
  logic [6:0] xv = 7'h24;
  logic [6:0] xw_raw = 7'h25;
  wire [6:0] xw;
  assign xw = xw_raw;
  xref_forced hx (.p(xw));
  initial #1 force hx.p = xv;
  wire [1:0] pl;
  pullup (pl[0]);
  pullup (pl[1]);
  pull_helper hp (.p(pl));
  mixed_helper hm0 (.p(mx));
  mixed_helper hm1 (.p(mixed_wide[6:0]));
  initial begin
    #2;
    `checkh(hq.p, 7'h3c);
    `checkh(qx, 7'h3c);
    `checkh(hw.p, 7'h00);
    `checkh(hm0.p, 7'h00);
    `checkh(mx, 7'h23);
    `checkh(hx.p, 7'h24);
    `checkh(xw, 7'h25);
    `checkh(hp.p, 2'b00);
    `checkh(pl, 2'b11);
    #2;
    `checkh(hq.p, 7'h21);
    `checkh(qx, 7'h21);
    `checkh(hm0.p, 7'h23);
    `checkh(hm1.p, 7'h34);
  end

  // Both names of a collapsed input net observe the same forced high impedance.
  bit zdrive = 0;
  logic [6:0] zraw = 7'h06;
  wire [6:0] znet;
  assign znet = zraw;
  collapsed_z_helper hz (
      .p(znet),
      .drive(zdrive)
  );
  initial begin
    #3;
    `checkh(hz.rhs === 7'bz, 1'b1);
    `checkh(znet === 7'bz, 1'b1);
    `checkh(hz.p === 7'bz, 1'b1);
    zdrive = 1;
    #1;
    `checkh(znet, 7'h29);
    `checkh(hz.p, 7'h29);
    zraw = 7'h31;
    #3;
    `checkh(znet, 7'h31);
    `checkh(hz.p, 7'h31);
  end

  // A pull from a sibling, including through another port, prevents input collapse.
  bit pull_take = 0, pull_drop = 0, pull_en = 0;
  logic [6:0] pull_raw = 7'h15;
  wire [6:0] pulled;
  assign pulled = pull_en ? pull_raw : 7'bz;
  pulled_force_helper ph (
      .p(pulled),
      .take(pull_take),
      .drop(pull_drop)
  );
  pull_forwarder pf (.p(pulled));
  initial begin
    #1;
    `checkh(pulled, 7'h7f);
    pull_take = 1;
    #1;
    `checkh(ph.p, 7'h00);
    `checkh(pulled, 7'h7f);
    pull_drop = 1;
    #1;
    `checkh(ph.p, 7'h7f);
    pull_en = 1;
    #1;
    `checkh(pulled, 7'h15);
    `checkh(ph.p, 7'h15);
  end

  // The same through a port declared without a net kind
  bit kind_pull_take = 0;
  wire [6:0] kind_pulled;
  kindless_pulled_force_helper kph (
      .p(kind_pulled),
      .take(kind_pull_take)
  );
  kindless_pull_forwarder kpf (.p(kind_pulled));
  initial begin
    #1;
    `checkh(kind_pulled, 7'h7f);
    kind_pull_take = 1;
    #1;
    `checkh(kph.p, 7'h00);
    `checkh(kind_pulled, 7'h7f);
  end

  // A pull through a selected sibling connection keeps the input net separate.
  bit selected_en = 0;
  logic [6:0] selected_raw = 7'h15;
  wire [6:0] selected_pull;
  assign selected_pull = selected_en ? selected_raw : 7'bz;
  bit_puller ps (.p(selected_pull[0]));
  selected_pull_force_helper hs (.p(selected_pull));
  initial begin
    #3;
    `checkh(selected_pull[0], 1'b1);
    `checkh(hs.p[0], 1'b0);
    #2;
    selected_en = 1;
    #1;
    `checkh(selected_pull, 7'h15);
    `checkh(hs.p, 7'h15);
  end

  // A composite RHS keeps its internal-only input-port force behavior.
  bit expr_value = 0;
  logic [6:0] expr_raw = 7'h21;
  wire [6:0] expr_net;
  assign expr_net = expr_raw;
  expression_rhs_helper he (
      .p(expr_net),
      .q(expr_value)
  );
  initial begin
    #2;
    `checkh(he.p, 7'h00);
    `checkh(expr_net, 7'h21);
    expr_value = 1;
    #0.5;
    `checkh(he.p, 7'h7f);
    `checkh(expr_net, 7'h21);
    #1.5;
    expr_raw = 7'h35;
    #1;
    `checkh(he.p, 7'h35);
  end

  // A net driven only through a hierarchical reference keeps its input port separate.
  logic [6:0] xref_raw = 7'h2b;
  assign xd.n = xref_raw;
  xref_driven_mid xd ();
  initial begin
    #2;
    `checkh(xd.h.p, 7'h00);
    `checkh(xd.n, 7'h2b);
    #2;
    `checkh(xd.h.p, 7'h2b);
    xref_raw = 7'h54;
    #1;
    `checkh(xd.n, 7'h54);
    `checkh(xd.h.p, 7'h54);
  end

  // Each forced through its port is one net with the wire it connects to
  logic [6:0] kind_raw = 7'h12;
  wire [6:0] kind_a, kind_n, kind_w, kind_s;
  assign kind_a = kind_raw;
  assign kind_n = kind_raw;
  assign kind_w = kind_raw;
  assign kind_s = kind_raw;
  kindless_input ka (.p(kind_a));
  kindless_input_nonansi kn (.p(kind_n));
  wire_input_nonansi kw (.p(kind_w));
  kindless_input_forcer ks (.p(kind_s));
  // Each variable keeps its value when the input port it drives is forced
  wire [6:0] var_n, var_a;
  assign var_n = kind_raw;
  assign var_a = kind_raw;
  var_input_nonansi vn (.p(var_n));
  var_input va (.p(var_a));
  initial begin
    #1.75;
    `checkh(vn.p, 7'h12);
    `checkh(vn.c_forcer.p, 7'h2a);
    `checkh(va.p, 7'h12);
    `checkh(va.c_forcer.p, 7'h2a);
    #1.25;
    `checkh(vn.p, 7'h13);
    `checkh(vn.c_forcer.p, 7'h13);
    `checkh(va.p, 7'h13);
    `checkh(va.c_forcer.p, 7'h13);
  end
  initial begin
    #1;
    force ka.p = 7'h6d;
    force kn.p = 7'h6d;
    force kw.p = 7'h6d;
    #1;
    `checkh(kind_a, 7'h6d);
    `checkh(kind_n, 7'h6d);
    `checkh(kind_w, 7'h6d);
    `checkh(kind_s, 7'h2a);
    `checkh(ks.p, 7'h2a);
    kind_raw = 7'h13;
    #1;
    `checkh(kind_a, 7'h6d);
    `checkh(kind_n, 7'h6d);
    `checkh(kind_w, 7'h6d);
    `checkh(kind_s, 7'h13);
    release ka.p;
    release kn.p;
    release kw.p;
    #1;
    `checkh(kind_a, 7'h13);
    `checkh(ka.p, 7'h13);
    `checkh(kind_n, 7'h13);
    `checkh(kn.p, 7'h13);
    `checkh(kind_w, 7'h13);
    `checkh(kw.p, 7'h13);
    kind_raw = 7'h14;
    #1;
    `checkh(kind_a, 7'h14);
    `checkh(kind_n, 7'h14);
    `checkh(kind_s, 7'h14);
  end

  // A value written after the force reaches the net, release restores its driver, and each
  // instance of the interface forces only its own net
  logic [6:0] if_raw0 = 7'h13, if_raw1 = 7'h2c;
  wire [6:0] if_net0, if_net1, if_seen;
  assign if_net0 = if_raw0;
  assign if_net1 = if_raw1;
  force_input_if fi0 (.p(if_net0));
  force_input_if fi1 (.p(if_net1));
  force_input_if_user fu (
      .i(fi0),
      .seen(if_seen)
  );
  virtual force_input_if if_vif;
  initial begin
    #1;
    `checkh(if_net0, 7'h13);
    fi0.take = 1;
    #1;
    `checkh(if_net0, 7'h00);
    `checkh(fi0.p, 7'h00);
    `checkh(if_net1, 7'h2c);
    fi0.rhs = 7'h4b;
    #1;
    `checkh(if_net0, 7'h4b);
    `checkh(if_seen, 7'h4b);
    if_vif = fi0;
    `checkh(if_vif.p, 7'h4b);
    fi1.rhs = 7'h35;
    fi1.take = 1;
    #1;
    `checkh(if_net1, 7'h35);
    `checkh(fi1.p, 7'h35);
    `checkh(if_net0, 7'h4b);
    fi0.drop = 1;
    if_raw0 = 7'h56;
    #1;
    `checkh(if_net0, 7'h56);
    `checkh(fi0.p, 7'h56);
    `checkh(if_net1, 7'h35);
    fi1.drop = 1;
    #1;
    `checkh(if_net1, 7'h2c);
    `checkh(fi1.p, 7'h2c);
    #3;
    `checkh(if_net0, 7'h3c);
    `checkh(if_seen, 7'h3c);
    #2;
    `checkh(if_net0, 7'h56);
    `checkh(if_seen, 7'h56);
  end

  // Forced to an input of the interface, the net takes the high impedance bits of that input
  logic [7:1] if_praw = 7'h19, if_qraw = 7'h2a;
  bit if_qen = 0;
  wire [7:1] if_pnet, if_qnet;
  assign if_pnet = if_praw;
  assign if_qnet = if_qen ? if_qraw : 7'b1z0zz1z;
  force_input_rhs_if fq (
      .p(if_pnet),
      .q(if_qnet)
  );
  initial begin
    #2;
    `checkh(if_pnet, 7'b1z0zz1z);
    `checkh(fq.p, 7'b1z0zz1z);
    if_qen = 1;
    #1;
    `checkh(if_pnet, 7'h2a);
    `checkh(fq.p, 7'h2a);
    #2;
    `checkh(if_pnet, 7'h19);
    `checkh(fq.p, 7'h19);
  end

  // A port of an interface with a connection other than a whole wire in another instance stays
  // a port of its own
  logic [6:0] if_local_raw = 7'h2d;
  logic [13:0] if_wide_raw = 14'h1a5b;
  wire [6:0] if_local;
  wire [13:0] if_wide;
  assign if_local = if_local_raw;
  assign if_wide = if_wide_raw;
  force_local_if fl0 (.p(if_local));
  force_local_if fl1 (.p(if_wide[13:7]));
  initial begin
    #2;
    `checkh(fl0.p, 7'h00);
    `checkh(if_local, 7'h2d);
    `checkh(fl1.p, 7'h00);
    `checkh(if_wide, 14'h1a5b);
    #2;
    `checkh(fl0.p, 7'h2d);
  end

  // Each wrapper instance forces its own ports to the values of its nested interface instance,
  // which procedural code writes, so the nets keep their drivers
  logic xb_clk = 0;
  logic [6:0] xb_raw0 = 7'h0a, xb_raw1 = 7'h21;
  wire xb_valid0, xb_valid1;
  wire [30:0] xb_addr0, xb_addr1;
  wire [2:0] xb_prot0, xb_prot1;
  wire [6:0] xb_data0, xb_data1, xb_net0, xb_net1;
  wire [3:1] xb_mid0, xb_mid1;
  // verilator lint_off ASCRANGE
  wire [2:5] xb_part0, xb_part1;
  // verilator lint_on ASCRANGE
  assign xb_valid0 = xb_raw0[0];
  assign xb_addr0 = {24'h0, xb_raw0};
  assign xb_prot0 = xb_raw0[2:0];
  assign xb_data0 = xb_raw0;
  assign xb_mid0 = xb_raw0[3:1];
  assign xb_part0 = xb_raw0[3:0];
  assign xb_net0 = xb_raw0;
  assign xb_valid1 = xb_raw1[0];
  assign xb_addr1 = {24'h0, xb_raw1};
  assign xb_prot1 = xb_raw1[2:0];
  assign xb_data1 = xb_raw1;
  assign xb_mid1 = xb_raw1[3:1];
  assign xb_part1 = xb_raw1[3:0];
  assign xb_net1 = xb_raw1;
  force_xref_wrap_if xw0 (
      .clk(xb_clk),
      .valid(xb_valid0),
      .addr(xb_addr0),
      .prot(xb_prot0),
      .data(xb_data0),
      .mid(xb_mid0),
      .part(xb_part0),
      .from_net(xb_net0)
  );
  force_xref_wrap_if xw1 (
      .clk(xb_clk),
      .valid(xb_valid1),
      .addr(xb_addr1),
      .prot(xb_prot1),
      .data(xb_data1),
      .mid(xb_mid1),
      .part(xb_part1),
      .from_net(xb_net1)
  );
  initial begin
    xw0.bus.valid = 1'b1;
    xw0.bus.addr = 31'h1234567;
    xw0.bus.prot = 3'h5;
    xw1.bus.addr = 31'h7654321;
    xw1.bus.prot = 3'h2;
    xw1.bus.oe = 1;
    xw1.bus.val = 7'h2a;
    xw1.bus.asc = 7'b0100110;
    #2;
    `checkh(xb_valid0, 1'h0);
    `checkh(xb_addr0, 31'h0000000a);
    `checkh(xb_prot0, 3'h2);
    `checkh(xb_data0, 7'h0a);
    `checkh(xb_mid0, 3'h5);
    `checkh(xb_part0, 4'ha);
    `checkh(xb_valid1, 1'h1);
    `checkh(xb_addr1, 31'h00000021);
    `checkh(xb_prot1, 3'h1);
    `checkh(xb_data1, 7'h21);
    `checkh(xb_mid1, 3'h0);
    `checkh(xb_part1, 4'h1);
    `checkh(xw0.from_net, 7'h55);
    xw0.bus.oe = 1;
    xw0.bus.addr = 31'h2468ace;
    xw1.bus.oe = 0;
    xw1.bus.valid = 1'b1;
    xb_raw0 = 7'h3e;
    xb_raw1 = 7'h46;
    #1;
    `checkh(xb_data0, 7'h3e);
    `checkh(xb_mid0, 3'h7);
    `checkh(xb_addr0, 31'h0000003e);
    `checkh(xb_data1, 7'h46);
    `checkh(xb_mid1, 3'h3);
    `checkh(xb_valid1, 1'h0);
    #3;
    `checkh(xb_valid0, 1'b0);
    `checkh(xb_addr0, 31'h3e);
    `checkh(xb_prot0, 3'h6);
    `checkh(xb_data0, 7'h3e);
    `checkh(xb_mid0, 3'h7);
    `checkh(xb_part0, 4'he);
    `checkh(xb_data1, 7'h46);
    `checkh(xb_valid1, 1'b0);
    `checkh(xb_part1, 4'h6);
    `checkh(xw0.from_net, 7'h3e);
  end

  // Forced from an interface port with a modport and from a module instance, which procedural
  // code writes, each instance forcing its own ports only
  force_xref_src_if xs0 ();
  force_xref_src_if xs1 ();
  logic [6:0] xm_raw = 7'h0c;
  wire [6:0] xm_data0, xm_data1, xm_leaf, xm_task, xm_forced, xm_unused0, xm_unused1, xm_unused2;
  assign xm_data0 = xm_raw;
  assign xm_data1 = xm_raw;
  assign xm_leaf = xm_raw;
  assign xm_task = xm_raw;
  assign xm_forced = xm_raw;
  force_xref_mod xm0 (
      .s(xs0),
      .data(xm_data0),
      .leaf_data(xm_leaf),
      .task_data(xm_task),
      .from_forced(xm_forced)
  );
  force_xref_mod xm1 (
      .s(xs1),
      .data(xm_data1),
      .leaf_data(xm_unused0),
      .task_data(xm_unused1),
      .from_forced(xm_unused2)
  );
  initial begin
    xs1.oe = 0;
    xs1.val = 7'h33;
    #2;
    `checkh(xm_data0, 7'h0c);
    `checkh(xm_data1, 7'h0c);
    `checkh(xm_leaf, 7'h0c);
    `checkh(xm_task, 7'h0c);
    `checkh(xm0.from_forced, 7'h3d);
    xs0.oe = 0;
    xs1.oe = 1;
    xm0.l.oe = 0;
    xm0.l.drive = 0;
    xm_raw = 7'h4d;
    #1;
    `checkh(xm_data0, 7'h4d);
    `checkh(xm_data1, 7'h4d);
    `checkh(xm_leaf, 7'h4d);
    `checkh(xm_task, 7'h4d);
    `checkh(xm0.task_data, xm0.l.task_data);
    #3;
    `checkh(xm_data0, 7'h4d);
    `checkh(xm_data1, 7'h4d);
    `checkh(xm_leaf, 7'h4d);
    `checkh(xm_task, 7'h4d);
    `checkh(xm0.from_forced, 7'h4d);
  end

  // Forced through upward references to different variables, which procedural code writes,
  // the ports only
  logic [6:0] xu_raw = 7'h0c;
  wire [6:0] xu_a, xu_b;
  assign xu_a = xu_raw;
  assign xu_b = xu_raw;
  force_xref_up_a xua (.p(xu_a));
  force_xref_up_b xub (.p(xu_b));
  initial begin
    #2;
    `checkh(xu_a, 7'h0c);
    `checkh(xu_b, 7'h31);
    xua.src.oe = 0;
    #1;
    `checkh(xu_a, 7'h0c);
    `checkh(xu_b, 7'h31);
    #3;
    `checkh(xu_a, 7'h0c);
    `checkh(xu_b, 7'h0c);
  end

  // A force does not reach an input port of the design top, driven from outside the design
  force_top_child ftw (.p(tw));
  initial begin
    #2;
    `checkh(ftw.p, 7'h24);
    `checkh(tw === 7'h24, 1'b0);
    #2;
    `checkh(ftw.p === tw, 1'b1);
  end

  // Released to the drivers of the shared net
  wire [6:0] fr_steady, fr_chain, fr_undriven;
  force_rel_drv frd0 (.o(fr_steady));
  force_rel_drv frd1 (.o(fr_chain));
  force_rel_const #(.EXP(7'h25)) frs (.p(fr_steady));
  force_rel_mid #(.EXP(7'h25)) frm (.p(fr_chain));
  force_rel_var #(.EXP(7'bz)) fru (.p(fr_undriven));
  initial begin
    #0.5;
    `checkh(fr_steady, 7'h25);
    `checkh(fr_chain, 7'h25);
    `checkh(fr_undriven, 7'bz);
    #1;
    `checkh(fr_steady, 7'h61);
    `checkh(fr_chain, 7'h52);
    `checkh(fr_undriven, 7'h52);
    #2;
    `checkh(fr_steady, 7'h25);
    `checkh(fr_chain, 7'h25);
    `checkh(frm.c.p, 7'h25);
    `checkh(fr_undriven, 7'bz);
  end

  // Forced through ports declared without a port kind
  logic [6:0] fk_raw = 7'h0a;
  wire [6:0] fk_direct, fk_bound, fk_pull, fk_none_p, fk_none_q, fk_none_r;
  assign fk_direct = fk_raw;
  assign fk_bound = fk_raw;
  assign fk_pull = 7'h03;
  assign fk_none_p = fk_raw;
  assign fk_none_q = fk_raw;
  assign fk_none_r = fk_raw;
  force_kind_child fkc (.p(fk_direct));
  force_kind_dut fkd (.d(fk_bound));
  force_pull_mid fkp (.p(fk_pull));
  force_top_child fkt (.p(ti));
  force_none_child fkn (
      .p(fk_none_p),
      .q(fk_none_q),
      .r(fk_none_r)
  );
  initial begin
    #0.5;
    `checkh(fk_direct, 7'h0a);
    `checkh(fkd.d, 7'h0a);
    #1;
    `checkh(fk_direct, 7'h4b);
    `checkh(fk_bound, 7'h4d);
    `checkh(fkd.d, 7'h4d);
    `checkh(fk_pull, 7'h03);
    `checkh(fkp.c.p, 7'h24);
    `checkh(fkt.p, 7'h24);
    `checkh(ti === 7'h24, 1'b0);
    `checkh(fk_none_q, 7'h2e);
    `checkh(fk_none_r, 7'h0a);
    `checkh(fkn.r, 7'h3f);
    `checkh(fk_none_p, 7'h0a);
    `checkh(fkn.p, 7'h1d);
    fk_raw = 7'h3b;
    #2;
    `checkh(fk_direct, 7'h3b);
    `checkh(fkc.p, 7'h3b);
    `checkh(fk_bound, 7'h3b);
    `checkh(fkd.d, 7'h3b);
    `checkh(fk_pull, 7'h03);
    `checkh(fkp.c.p, 7'h03);
    `checkh(fkt.p === ti, 1'b1);
  end

  // Forced from nets
  logic fn_clk = 0;
  logic [6:0] fn_seen;
  logic [6:0] fn_raw = 7'h4e;
  wire [6:0] fn_data, fn_local;
  assign fn_local = fn_raw;
  force_net_dut fnd (
      .clk(fn_clk),
      .data(fn_data),
      .local_data(fn_local),
      .seen(fn_seen)
  );
  initial begin
    fnd.h.w.active = 1;
    #1;
    `checkh(fn_data, 7'bz);
    `checkh(fn_local, 7'h4e);
    fnd.h.w.src.cb.data <= 7'h5a;
    fnd.h.w.val = 7'h2c;
    fnd.h.w.oe = 1;
    fn_clk = 1;
    #1;
    `checkh(fnd.data, 7'h5a);
    `checkh(fn_data, 7'h5a);
    `checkh(fn_local, 7'h4e);
    fn_clk = 0;
    fnd.h.w.src.cb.data <= 7'h13;
    fnd.h.w.oe = 0;
    #1;
    fn_clk = 1;
    #1;
    `checkh(fn_seen, 7'h5a);
    `checkh(fn_data, 7'h13);
    `checkh(fn_local, 7'h4e);
    fn_clk = 0;
    #1;
    fn_clk = 1;
    #1;
    `checkh(fn_seen, 7'h13);
    fnd.h.w.done = 1;
    #1;
    `checkh(fn_local, 7'h4e);
    `checkh(fnd.h.w.local_data, 7'h4e);
  end

  // Forced, remaining separate
  logic [6:0] fs_raw = 7'h0b;
  logic fs_oe = 1;
  wire [6:0] fs_pull, fs_undriven, fs_input, fs_z, fs_self, fs_self2;
  wire fs_cmp;
  assign fs_pull = fs_raw;
  assign fs_undriven = fs_raw;
  assign fs_input = fs_raw;
  assign fs_cmp = fs_raw[0];
  assign fs_self = fs_oe ? fs_raw : 7'bz;
  assign fs_self2 = fs_oe ? fs_raw : 7'bz;
  // Forced to a net that is forced itself, remaining separate
  logic [6:0] frhs_raw = 7'h0c;
  wire [6:0] frhs_net;
  assign frhs_net = frhs_raw;
  force_frhs_child ffr (.p(frhs_net));
  initial begin
    #1.5;
    `checkh(ffr.p, 7'h33);
    `checkh(frhs_net, 7'h0c);
    force ffr.s = 7'h44;
    #0.5;
    `checkh(ffr.p, 7'h44);
    `checkh(frhs_net, 7'h0c);
  end

  force_sep_child fsc (
      .p_pull(fs_pull),
      .p_undriven(fs_undriven),
      .p_input(fs_input),
      .p_cmp(fs_cmp),
      .p_self(fs_self),
      .in(fs_z)
  );
  force_self_mid fsm (.q(fs_self2));
  initial begin
    #0.5;
    `checkh(fsc.p_pull, 7'h0b);
    `checkh(fsc.p_cmp, 1'b1);
    #1;
    `checkh(fs_pull, 7'h0b);
    `checkh(fsc.p_pull[0], 1'b1);
    `checkh(fsc.p_pull[3], 1'b1);
    `checkh(fs_undriven, 7'h0b);
    `checkh(fs_input, 7'h0b);
    `checkh(fs_cmp, 1'b1);
    `checkh(fsc.p_cmp, 1'b0);
    `checkh(fs_self, 7'h0b);
    `checkh(fsc.p_self, 7'h0b);
    `checkh(fsm.c.p, 7'h0b);
    fsc.oe = 1;
    fsc.cmp_val = 1'b0;
    fs_oe = 0;
    #0.5;
    `checkh(fs_pull, 7'h0b);
    `checkh(fsc.p_pull, 7'h11);
    `checkh(fs_cmp, 1'b1);
    `checkh(fsc.p_cmp, 1'b0);
    `checkh(fs_self, 7'bz);
    `checkh(fsc.p_self, 7'bz);
    `checkh(fs_self2, 7'bz);
    `checkh(fsm.c.p, 7'bz);
    fs_oe = 1;
    #1.5;
    `checkh(fsc.p_pull, 7'h0b);
    `checkh(fsc.p_undriven, 7'h0b);
    `checkh(fsc.p_input, 7'h0b);
    `checkh(fsc.p_cmp, 1'b1);
    `checkh(fsc.p_self, 7'h0b);
    `checkh(fsm.c.p, 7'h0b);
  end

  // Forced to nets also driven by an instance, only in parts or only by a bufif, remaining
  // separate
  logic [6:0] fg_raw = 7'h0d;
  wire [6:0] fg_out, fg_inout, fg_part, fg_bufif;
  assign fg_out = fg_raw;
  assign fg_inout = fg_raw;
  assign fg_part = fg_raw;
  assign fg_bufif = fg_raw;
  force_guard_out fgo (.p(fg_out));
  force_guard_inout fgi (.p(fg_inout));
  force_guard_part fgp (.p(fg_part));
  force_guard_bufif fgb (.p(fg_bufif));
  initial begin
    #2;
    `checkh(fg_out, 7'h0d);
    `checkh(fgo.p, 7'h2c);
    `checkh(fg_inout, 7'h0d);
    `checkh(fgi.p, 7'h2c);
    `checkh(fg_part, 7'h0d);
    `checkh(fgp.p, 7'h2c);
    `checkh(fg_bufif, 7'h0d);
    `checkh(fgb.p, 7'h2c);
  end

  // Forced to nets whose selectors procedural code writes, the ports only
  logic [6:0] fp_raw = 7'h2b;
  logic fp_sel = 0;
  wire [6:0] fp_en, fp_diag, fp_bufif;
  assign fp_en = fp_raw;
  assign fp_diag = fp_raw;
  assign fp_bufif = fp_raw;
  force_fp_en fpe (.p(fp_en));
  force_fp_bufif fpb (.p(fp_bufif));
  force_fp_diag fpd (
      .p(fp_diag),
      .sel_in(fp_sel)
  );
  initial begin
    #2;
    `checkh(fp_en, 7'h2b);
    `checkh(fp_diag, 7'h2b);
    `checkh(fp_bufif, 7'h2c);
    #2;
    `checkh(fp_en, 7'h2b);
    `checkh(fpe.p, 7'h2b);
    `checkh(fp_diag, 7'h2b);
    `checkh(fp_bufif, 7'h2b);
  end

  // The same force in two instances of a DUT, each collapsing with its own connection
  logic ft_clk = 0;
  logic [6:0] ft_seen0, ft_seen1;
  logic [6:0] ft_raw0 = 7'h3d, ft_raw1 = 7'h21;
  wire [6:0] ft_data0, ft_data1, ft_local0, ft_local1;
  assign ft_local0 = ft_raw0;
  assign ft_local1 = ft_raw1;
  force_two_dut ftd0 (
      .clk(ft_clk),
      .data(ft_data0),
      .local_data(ft_local0),
      .seen(ft_seen0)
  );
  force_two_dut ftd1 (
      .clk(ft_clk),
      .data(ft_data1),
      .local_data(ft_local1),
      .seen(ft_seen1)
  );
  initial begin
    ftd0.h.w.active = 1;
    ftd1.h.w.active = 1;
    #1;
    `checkh(ft_data0, 7'bz);
    `checkh(ft_data1, 7'bz);
    ftd0.h.w.src.cb.data <= 7'h12;
    ftd1.h.w.src.cb.data <= 7'h34;
    ft_clk = 1;
    #1;
    `checkh(ftd0.data, 7'h12);
    `checkh(ftd1.data, 7'h34);
    `checkh(ft_data0, 7'h12);
    `checkh(ft_data1, 7'h34);
    ft_clk = 0;
    #1;
    ft_clk = 1;
    #1;
    // Each DUT sampled its own value
    `checkh(ft_seen0, 7'h12);
    `checkh(ft_seen1, 7'h34);
    ft_clk = 0;
    ftd0.h.w.done = 1;
    ftd1.h.w.done = 1;
    #1;
    // Released, each takes the value of its own driver again
    `checkh(ft_data0, 7'bz);
    `checkh(ft_data1, 7'bz);
    `checkh(ftd0.data, 7'bz);
    `checkh(ftd1.data, 7'bz);
  end

  // Forced to values reading the connection of the port, remaining separate
  logic [6:0] fb_raw = 7'h52;
  wire [6:0] fb_net, fb_sel, fb_var, fb_func;
  logic [6:0] fb_var_rhs;
  assign fb_net = fb_raw;
  assign fb_sel = fb_raw;
  assign fb_var = fb_raw;
  assign fb_func = fb_raw;
  always_comb fb_var_rhs = fb_var ^ 7'h01;
  force_fb_net ffbn (.p(fb_net));
  force_fb_sel ffbs (.p(fb_sel));
  force_fb_var ffbv (.p(fb_var));
  force_fb_func ffbf (.p(fb_func));
  initial begin
    #2;
    `checkh(fb_net, 7'h52);
    `checkh(ffbn.p, 7'h53);
    `checkh(fb_sel, 7'h52);
    `checkh(ffbs.p, 7'h53);
    `checkh(fb_var, 7'h52);
    `checkh(ffbv.p, 7'h53);
    `checkh(fb_func, 7'h52);
    `checkh(ffbf.p, 7'h53);
    #2;
    `checkh(ffbn.p, 7'h52);
    `checkh(ffbs.p, 7'h52);
    `checkh(ffbv.p, 7'h52);
    `checkh(ffbf.p, 7'h52);
  end

  // Forced to variables read from each other's connections, remaining separate
  logic [6:0] fbx_raw = 7'h40;
  wire [6:0] fbx_na, fbx_nb;
  logic [6:0] fbx_ra, fbx_rb;
  assign fbx_na = fbx_raw;
  assign fbx_nb = fbx_raw;
  always_comb fbx_ra = fbx_na ^ 7'h01;
  always_comb fbx_rb = fbx_nb ^ 7'h02;
  force_fb_cross_a ffxa (.p(fbx_na));
  force_fb_cross_b ffxb (.p(fbx_nb));
  initial begin
    #2;
    `checkh(fbx_na, 7'h40);
    `checkh(fbx_nb, 7'h40);
    `checkh(ffxa.p, 7'h42);
    `checkh(ffxb.p, 7'h41);
  end

  // Forced from a net whose selector a class method sets once, collapsing
  logic fc_clk = 0;
  logic [6:0] fc_seen;
  wire [6:0] fc_data;
  force_cls_dut fcd (
      .clk(fc_clk),
      .data(fc_data),
      .seen(fc_seen)
  );
  initial begin
    fork
      fcd.h.w.m_proxy.watch();
    join_none
  end
  initial begin
    force_cls_component component;
    component = new;
    component.build(fcd.h.w.m_proxy);
    #1;
    `checkh(fc_data, 7'bz);
    fcd.h.w.src.cb.data <= 7'h5a;
    fc_clk = 1;
    #1;
    `checkh(fcd.data, 7'h5a);
    `checkh(fc_data, 7'h5a);
    fc_clk = 0;
    #1;
    fc_clk = 1;
    #1;
    `checkh(fc_seen, 7'h5a);
  end

  // Forced from a net whose selector class code toggles with the connection, remaining separate
  logic [6:0] ftg_raw = 7'h52;
  wire [6:0] ftg_net;
  assign ftg_net = ftg_raw;
  force_tog_child ftg (.p(ftg_net));
  initial begin
    #0.5;
    ftg_raw = 7'h55;
    #1.5;
    `checkh(ftg_net, 7'h55);
    `checkh(ftg.p, 7'h11);
    #2;
    `checkh(ftg.p, 7'h55);
  end

  // Forced to a variable read from the connection through a virtual interface, remaining
  // separate
  logic [6:0] fv_raw = 7'h52;
  wire [6:0] fv_net;
  logic [6:0] fv_rhs;
  bit fv_ready;
  assign fv_net = fv_raw;
  force_vif_if fvi (fv_net);
  virtual force_vif_if fv_vif;
  initial begin
    fv_vif = fvi;
    #1;
    fv_ready = 1;
  end
  always_comb fv_rhs = fv_ready ? (fv_vif.r ^ 7'h01) : 7'h53;
  force_fb_vif ffbvi (.p(fv_net));
  // Forced to a net another force and release follow the connection of, remaining separate
  logic [6:0] fa_raw = 7'h52, fa_raw_aux = 7'h53;
  wire [6:0] fa_net, fa_aux;
  logic [6:0] fa_rhs;
  assign fa_net = fa_raw;
  assign fa_aux = fa_raw_aux;
  always @(fa_net) begin
    if (fa_net[0]) force fa_aux = 7'h52;
    else release fa_aux;
  end
  always_comb fa_rhs = fa_aux;
  force_fb_activation ffba (.p(fa_net));
  initial begin
    #3;
    `checkh(fv_net, 7'h52);
    `checkh(ffbvi.p, 7'h53);
    `checkh(fa_net, 7'h52);
    `checkh(ffba.p, 7'h53);
    #2;
    `checkh(ffbvi.p, 7'h52);
    `checkh(ffba.p, 7'h52);
  end

  // Forced to an input port of the module, open in another instance, collapsing
  logic [6:0] fo_raw = 7'h52, fo_val = 7'h35;
  wire [6:0] fo_net, fo_open;
  assign fo_net = fo_raw;
  assign fo_open = fo_raw;
  force_open_child foc0 (
      .p(fo_net),
      .q(fo_val)
  );
  force_open_child foc1 (
      .p(fo_open),
      .q()
  );
  initial begin
    #2;
    `checkh(fo_net, 7'h35);
    `checkh(foc0.p, 7'h35);
    #3;
    `checkh(fo_net, 7'h52);
  end

  // Forced to values read from the connection through code of other kinds, including a clocked
  // process, remaining separate
  logic [6:0] cv_raw = 7'h52;
  wire [6:0] cv_out_net, cv_out, cv_in_net, cv_in_q, cv_wait_net, cv_ck_net, cv_dpi_net;
  wire [6:0] cv_x_net, cv_cls_net, cv_clk_net;
  assign cv_out_net = cv_raw;
  assign cv_in_net = cv_raw;
  assign cv_in_q = cv_in_net ^ 7'h01;
  assign cv_wait_net = cv_raw;
  assign cv_ck_net = cv_raw;
  assign cv_dpi_net = cv_raw;
  assign cv_x_net = cv_raw;
  assign cv_cls_net = cv_raw;
  assign cv_clk_net = cv_raw;
  initial #10 cv_raw = 7'h52;
  force_cv_child cvc (
      .i(cv_out_net),
      .o(cv_out)
  );
  force_cv_leaf #(1) cv_out_leaf (.p(cv_out_net));
  always_comb cv_out_leaf.rhs = cv_out;
  force_cv_inputs cv_in_leaf (
      .p(cv_in_net),
      .q(cv_in_q)
  );
  force_cv_leaf #(2) cv_wait_leaf (.p(cv_wait_net));
  always begin
    wait (cv_wait_net[0]);
    cv_wait_leaf.rhs = 7'h52;
    wait (!cv_wait_net[0]);
    cv_wait_leaf.rhs = 7'h53;
  end
  clocking cv_cb @(cv_ck_net);
    input #0 sampled = cv_ck_net;
  endclocking
  force_cv_leaf #(3) cv_ck_leaf (.p(cv_ck_net));
  always_comb cv_ck_leaf.rhs = cv_cb.sampled ^ 7'h01;
  force_cv_leaf #(4) cv_dpi_leaf (.p(cv_dpi_net));
  // Whatever calls it may read the net
  export "DPI-C" function cv_dpi_set;
  function void cv_dpi_set(input logic [6:0] value);
    cv_dpi_leaf.rhs = value;
  endfunction
  // Another instance of the module forcing, connected to the net, but not forcing it
  force_cv_leaf #(5) cv_x_leaf (.p(cv_x_net));
  force_cv_leaf #(5) cv_x_reader (.p(cv_x_net));
  always_comb cv_x_leaf.rhs = cv_x_reader.p ^ 7'h01;
  force_cv_task_if cv_task_if (.bus(cv_cls_net));
  force_cv_leaf #(6) cv_cls_leaf (.p(cv_cls_net));
  always_comb cv_cls_leaf.rhs = cv_task_if.x;
  force_cv_runner cv_runner;
  logic cv_clk = 0;
  bit cv_clk_reset = 1;
  force_cv_leaf #(7) cv_clk_leaf (.p(cv_clk_net));
  always @(posedge cv_clk) cv_clk_leaf.rhs <= cv_clk_reset ? 7'h10 : cv_clk_net ^ 7'h01;
  initial begin
    cv_out_leaf.go = 1;
    cv_wait_leaf.go = 1;
    cv_wait_leaf.rhs = 7'h11;
    cv_ck_leaf.go = 1;
    cv_dpi_leaf.go = 1;
    cv_dpi_leaf.rhs = 7'h11;
    cv_x_leaf.go = 1;
    cv_cls_leaf.go = 1;
    cv_runner = new;
    cv_runner.vif = cv_task_if;
    fork
      cv_runner.run();
    join_none
    cv_clk_leaf.go = 1;
    #1.5;
    `checkh(cv_out_net, 7'h52);
    `checkh(cv_out_leaf.p, 7'h53);
    `checkh(cv_in_net, 7'h52);
    `checkh(cv_in_leaf.p, 7'h53);
    `checkh(cv_wait_net, 7'h52);
    `checkh(cv_wait_leaf.p, 7'h11);
    `checkh(cv_ck_net, 7'h52);
    `checkh(cv_dpi_net, 7'h52);
    `checkh(cv_dpi_leaf.p, 7'h11);
    `checkh(cv_x_net, 7'h52);
    `checkh(cv_x_leaf.p, 7'h53);
    `checkh(cv_cls_net, 7'h52);
    `checkh(cv_cls_leaf.p, 7'h11);
    cv_clk = 1;
    #0.2;
    `checkh(cv_clk_net, 7'h52);
    `checkh(cv_clk_leaf.p, 7'h10);
    cv_clk = 0;
    cv_clk_reset = 0;
    #0.1;
    cv_clk = 1;
    #0.1;
    `checkh(cv_clk_net, 7'h52);
    `checkh(cv_clk_leaf.p, 7'h53);
    #1.5;
    `checkh(cv_clk_net, 7'h52);
    `checkh(cv_out_leaf.p, 7'h52);
  end

  // Forced from a net a clocking block drives on a clock from a generator, collapsing
  wire gen_clk;
  wire [6:0] gen_data;
  logic [6:0] gen_seen;
  force_gen_clk_if gen_ci (.clk(gen_clk));
  force_gen_dut gend (
      .clk(gen_clk),
      .data(gen_data),
      .seen(gen_seen)
  );
  force_gen_driver gen_drv;
  force_gen_monitor gen_mon;
  initial begin
    gen_drv = new;
    gen_drv.vif = gen_ci;
    gen_mon = new;
    gen_mon.vif = gend.h.bus;
    fork
      gen_drv.run();
      gen_mon.run();
    join_none
    gend.h.active = 1;
    #1;
    `checkh(gen_data, 7'bz);
    gend.h.bus.drv_cb.data <= 7'h5a;
    #20;
    `checkh(gen_data, 7'h5a);
    `checkh(gend.data, 7'h5a);
    `checkh(gen_seen, 7'h5a);
    `checkh(gen_mon.seen > 0, 1'b1);
  end

  // Forced to a net another instance of a reader of the connection reads, collapsing
  logic [6:0] rd_raw_a = 7'h12, rd_raw_b = 7'h35;
  logic rd_z = 0;
  wire [6:0] rd_a, rd_b, rd_seen_a, rd_seen_b;
  assign rd_a = rd_raw_a;
  assign rd_b = rd_z ? 7'bz : rd_raw_b;
  force_rd_forcer rdf (.p(rd_a));
  force_rd_reader rdr0 (
      .p(rd_a),
      .q(rd_seen_a)
  );
  force_rd_reader rdr1 (
      .p(rd_b),
      .q(rd_seen_b)
  );
  initial begin
    #2;
    `checkh(rd_a, 7'h35);
    `checkh(rd_seen_a, 7'h35);
    `checkh(rd_seen_b, 7'h35);
    `checkh(rdf.p, 7'h35);
    rd_z = 1;
    #1;
    `checkh(rd_a, 7'bz);
    `checkh(rdf.p, 7'bz);
    #2;
    `checkh(rd_a, 7'h12);
    `checkh(rdf.p, 7'h12);
  end

  // Forced to a value reading the port of another instance, remaining separate
  logic [6:0] xi_raw = 7'h52;
  wire [6:0] xi_net;
  assign xi_net = xi_raw;
  force_xinst_child xi0 (.p(xi_net));
  force_xinst_child xi1 (.p(xi_net));
  initial begin
    xi0.go = 1;
    #2;
    `checkh(xi_net, 7'h52);
    `checkh(xi0.p, 7'h53);
  end

  // Forced, within a module, to a net a clocking block drives on a clock made from the net
  // connected to the module, remaining separate
  logic [6:0] ch_raw = 7'h52;
  wire [6:0] ch_net;
  wire ch_clk;
  assign ch_net = ch_raw;
  assign ch_clk = ch_net[0];
  force_chain_mid ch_mid (.i(ch_net));
  force_chain_src_if ch_src (.clk(ch_clk));
  assign ch_src.data = 7'bz;
  initial begin
    #0.5 ch_src.cb.data <= 7'h01;
    #2.5;
    `checkh(ch_net, 7'h52);
  end

  // Forced to a net a delayed continuous assignment drives, collapsing
  wire [6:0] dl_net;
  assign dl_net = 7'h52;
  force_dly_child dlc (.p(dl_net));
  initial begin
    #4;
    `checkh(dl_net, 7'h35);
    #4;
    `checkh(dl_net, 7'h52);
  end

  // Forced to nets clocking blocks drive on clocks from each other's connection, remaining
  // separate
  logic [6:0] cr_raw1 = 7'h52, cr_raw2 = 7'h52;
  logic cr_kick = 0;
  wire [6:0] cr_bus1, cr_bus2;
  wire cr_clk1, cr_clk2;
  assign cr_bus1 = cr_raw1;
  assign cr_bus2 = cr_raw2;
  assign cr_clk1 = (cr_bus2 === 7'bz) ? cr_kick : cr_bus2[0];
  assign cr_clk2 = (cr_bus1 === 7'bz) ? cr_kick : cr_bus1[0];
  force_cross_a cra (.p(cr_bus1));
  force_cross_b crb (.p(cr_bus2));
  force_cross_src_if #(1) cr_s1 (.clk(cr_clk1));
  force_cross_src_if #(2) cr_s2 (.clk(cr_clk2));
  assign cr_s1.d = 7'bz;
  assign cr_s2.d = 7'bz;
  bit cr_t1, cr_t2;
  always @(cr_s1.cb) begin
    cr_t1 = ~cr_t1;
    cr_s1.cb.d <= cr_t1 ? 7'h54 : 7'h2b;
  end
  always @(cr_s2.cb) begin
    cr_t2 = ~cr_t2;
    cr_s2.cb.d <= cr_t2 ? 7'h54 : 7'h2b;
  end
  initial begin
    #2 cr_kick = 1;
    #1;
    `checkh(cr_bus1, 7'h52);
    `checkh(cr_bus2, 7'h52);
  end

  // Forced to a net selected by a net another forced port drives, remaining separate
  logic [6:0] cf_raw = 7'h52;
  wire [6:0] cf_bus, cf_rhs;
  wire cf_s;
  bit cf_off;
  assign cf_bus = cf_raw;
  assign cf_s = 1'b1;
  assign cf_rhs = cf_off ? 7'bz : (cf_s ? 7'h2b : 7'h54);
  force_cfix_child cfc (.p(cf_bus));
  force_cfix_other cfo (.q(cf_s));
  initial begin
    #3;
    `checkh(cf_bus, 7'h52);
    `checkh(cfc.p, 7'h2b);
  end

  // Forced to each other's connection, remaining separate
  logic [6:0] mu_raw0 = 7'h11, mu_raw1 = 7'h22;
  bit mu_off;
  wire [6:0] mu_n0, mu_n1;
  assign mu_n0 = mu_off ? 7'bz : mu_raw0;
  assign mu_n1 = mu_off ? 7'bz : mu_raw1;
  force_mutual_a mua (.p(mu_n0));
  force_mutual_b mub (.p(mu_n1));
  initial begin
    #2;
    `checkh(mu_n0, 7'h11);
    `checkh(mu_n1, 7'h22);
    `checkh(mua.p, 7'h22);
    `checkh(mub.p, 7'h11);
  end

  // Forced from nets of an interface two parameterizations of a wrapper share, remaining
  // separate
  logic cl_clk = 0;
  logic [6:0] cl_raw = 7'h7f;
  wire [6:0] cl_n0, cl_n1;
  assign cl_n0 = cl_raw;
  assign cl_n1 = cl_raw;
  force_clone_wrap_if #(0) clw0 (
      .clk(cl_clk),
      .data(cl_n0)
  );
  force_clone_wrap_if #(1) clw1 (
      .clk(cl_clk),
      .data(cl_n1)
  );
  initial begin
    clw0.active = 1;
    clw1.active = 1;
    #1;
    clw0.src.cb.data <= 7'h01;
    clw1.src.cb.data <= 7'h02;
    cl_clk = 1;
    #1;
    `checkh(cl_n0, 7'h7f);
    `checkh(cl_n1, 7'h7f);
  end

  initial begin
    #20;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
