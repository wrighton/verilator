// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A clocking block output driving an input net port of its interface, where the port is not
// coerced to inout, which ASSIGNIN is then told of (IEEE 1800-2023 23.3.3.1), and drivers of
// coerced ports whose values depend on strengths, which it is also told of

interface ifc_const (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_zdrive (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_czdrive (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_izdrive (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    inout data;
  endclocking
endinterface

interface ifc_kzdrive (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

class kz_driver;
  virtual ifc_kzdrive vif;
  task drive();
    vif.cb.data <= 'z;
  endtask
endclass

// A port of a packed array whose bits a connection numbers otherwise
module ranged (
    input wire [1:0][3:0] p,
    input logic [7:0] d
);
  assign p = d;
endmodule

interface ifc_vzdrive (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_mzdrive (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
  modport tx(clocking cb);
endinterface

interface ifc_pzdrive (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

// A port driven in part inside, which an instance leaves open, so its other bits are z
module part_open (
    input wire [3:0] p,
    input logic d
);
  assign p[0] = d;
endmodule

// A port driven in part inside, connected to a net nothing else drives, so its other bits are z
module part_conn (
    input wire [3:0] p,
    input logic d
);
  assign p[0] = d;
endmodule

interface ifc_off (
    input logic clk,
    input logic [15:8] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_narrow (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_var (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_var_written (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_var_two (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

// A driver of a strength, a gate on a port declared without a net type
module str_kind (
    pad,
    seen
);
  input pad;
  output seen;
  buf (weak0, weak1) p0 (pad, 1'b1);
  assign seen = pad;
endmodule

// A driver of a strength on a port declared as a wire, connected to a select
module str_sel (
    input wire pad,
    output seen
);
  buf (weak0, weak1) p0 (pad, 1'b1);
  assign seen = pad;
endmodule

// Two drivers of a strength
module two_weak (
    pad,
    seen
);
  input pad;
  output seen;
  buf (weak0, weak1) p0 (pad, 1'b1);
  buf (weak0, weak1) p1 (pad, 1'b1);
  assign seen = pad;
endmodule

// An output port connection of an instance with a driver of a strength inside
module weak_out (
    output o
);
  assign (weak0, weak1) o = 1'b1;
endmodule
module mid (
    input wire pad,
    output seen
);
  weak_out w (.o(pad));
  assign seen = pad;
endmodule

// A port with a continuous assignment of its own, also driven by a weak driver of a bound
// instance
module weak_src (
    output wire q,
    input wire d
);
  assign (weak0, weak1) q = d;
endmodule
module bound_dut (
    input wire [1:0] p,
    input wire strong_d
);
  assign p[0] = strong_d;
endmodule
bind bound_dut weak_src u_weak (
    .q(p[0]),
    .d(1'b1)
);

// A port with a continuous assignment of its own and a pull
module pulled (
    input wire p,
    input wire d
);
  pullup (p);
  assign p = d;
endmodule

// A clocking block output driving a port connected to a concatenation, a part-select, or an
// element of another port by a hierarchical reference, or of an unpacked type
interface ifc_cat (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface
interface ifc_psel (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface
interface ifc_hier (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface
interface ifc_arr (
    input logic clk,
    input logic [7:0] data[2]
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface
module sink (
    input logic [7:0] in_data[2]
);
endmodule

// A continuous assignment driving a port connected to a bit of a net with a weak driver
module weak_inout (
    inout wire o
);
  assign (weak0, weak1) o = 1'b1;
endmodule
module bit_leaf (
    input wire p,
    input wire s
);
  assign p = s;
endmodule

// A continuous assignment driving a port connected to a net of another module by a
// hierarchical reference, which the port does not take as an inout
module holder;
  wire n;
endmodule
module xref_leaf (
    input wire p,
    input wire s
);
  assign p = s;
endmodule

// A clocking block output driving a port connected, two and three levels up, to a variable
interface ifc_up (
    input logic clk,
    input logic [3:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface
module up2 (
    input logic clk,
    input wire [3:0] b
);
  ifc_up i (
      .clk(clk),
      .data(b)
  );
endmodule
interface ifc_up3 (
    input logic clk,
    input logic [3:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface
module up3_inner (
    input logic clk,
    input wire [3:0] c
);
  ifc_up3 i (
      .clk(clk),
      .data(c)
  );
endmodule
module up3 (
    input logic clk,
    input wire [3:0] b
);
  up3_inner m (
      .clk(clk),
      .c(b)
  );
endmodule

// A continuous assignment driving a port connected, through another input port, to a part of a
// net another of whose bits that port drives, by a hierarchical reference
module part_leaf (
    input wire [3:0] a
);
  assign a = 4'h5;
endmodule
module part_mid (
    input wire [7:0] b
);
  assign b[7:6] = 2'b11;
  part_leaf l (.a(b[5:2]));
endmodule
module part_holder;
  wire [7:0] w;
endmodule

// A continuous assignment driving a port of an unpacked type that one instance connects and one
// leaves open
module arr_leaf (
    input wire [3:0] a[2]
);
  assign a[0] = 4'h5;
  assign a[1] = 4'h6;
endmodule

// A driver of high impedance on a port of a packed structure type connected to a vector net
typedef struct packed {
  logic [3:0] hi;
  logic [3:0] lo;
} s_t;
module struct_leaf (
    input wire s_t p,
    input logic e
);
  assign p = e ? 8'h5a : 'z;
endmodule

// A driver of a strength of a port no instance connects
module open_weak (
    input wire p
);
  assign (weak0, weak1) p = 1'b1;
endmodule

// A continuous assignment driving a port declared as a wired-and net
module wand_port (
    input wand [7:0] a,
    input logic [7:0] s
);
  assign a = s;
endmodule

// A continuous assignment driving a port connected whole to a net another instance drives a bit
// of weakly, and the same two and three levels down through other ports
module weak_bit_src (
    inout wire q
);
  assign (weak0, weak1) q = 1'b1;
endmodule
module whole_leaf (
    input wire [1:0] p,
    input wire [1:0] d
);
  assign p = d;
endmodule
module chain_leaf (
    input wire x,
    input wire d
);
  assign x = d;
endmodule
module chain_mid (
    input wire x,
    input wire d
);
  chain_leaf l (
      x,
      d
  );
endmodule
module chain_leaf3 (
    input wire x,
    input wire d
);
  assign x = d;
endmodule
module chain_mid3_inner (
    input wire x,
    input wire d
);
  chain_leaf3 l (
      x,
      d
  );
endmodule
module chain_mid3 (
    input wire x,
    input wire d
);
  chain_mid3_inner m (
      x,
      d
  );
endmodule

// A continuous assignment driving a port whose connection, one and two levels up, is forced and
// released
module force_leaf (
    input wire p,
    input wire d
);
  assign p = d;
endmodule
module force_mid (
    input wire p,
    input wire d
);
  force_leaf l (
      p,
      d
  );
endmodule
module force_leaf2 (
    input wire p,
    input wire d
);
  assign p = d;
endmodule

// Ports no instance connects, of modules whose unconnected inputs are pulled, driven inside
`unconnected_drive pull1
module ud_tri (
    input wire x,
    input logic d
);
  assign x = d ? 1'bz : 1'b0;
endmodule
`nounconnected_drive
`unconnected_drive pull0
module ud_strong (
    input wire x,
    input logic d
);
  assign x = d;
endmodule
`nounconnected_drive

// Ports with a default value, which drives the port where an instance omits it
interface dflt_conn (
    input logic clk,
    input wire [7:0] data = 8'h0f
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface
interface dflt_omit (
    input logic clk,
    input wire [7:0] data = 8'h0f
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface
interface dflt_both (
    input logic clk,
    input wire [7:0] data = 8'h0f
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

module t (
    input logic clk,
    input logic [7:0] top_data,
    input wire top_whole
);
  // Test: a top-level port
  clocking cb @(posedge clk);
    output top_data;
  endclocking

  // Test: a constant
  ifc_const u_const (
      .clk(clk),
      .data(8'h00)
  );
  // Test: a narrower net, needing extension
  // verilator lint_off WIDTHEXPAND
  wire [3:0] n_narrow;
  // Test: a port of bits numbered other than those of its connection, which has another driver
  wire [7:0] n_off;
  assign n_off = top_data[0] ? 8'h5a : 8'hzz;
  ifc_off u_off (
      .clk(clk),
      .data(n_off)
  );
  ifc_narrow u_narrow (
      .clk(clk),
      .data(n_narrow)
  );
  // verilator lint_on WIDTHEXPAND
  // Test: a variable
  logic [7:0] v_var;
  ifc_var u_var (
      .clk(clk),
      .data(v_var)
  );
  // Test: a variable written elsewhere
  logic [7:0] v_written;
  ifc_var_written u_var_written (
      .clk(clk),
      .data(v_written)
  );
  initial v_written = 8'h22;
  // Test: a variable two interfaces connect to
  logic [7:0] v_two;
  ifc_var_two u_var_two_a (
      .clk(clk),
      .data(v_two)
  );
  ifc_var_two u_var_two_b (
      .clk(clk),
      .data(v_two)
  );

  // Test: drivers of a strength, an output port connection, a bound instance's driver of a
  // strength, and a pull, of coerced ports, whose values depend on strengths across ports
  logic d = 1'b0;
  wire p_kind, s_kind, s_sel, p_two, s_two, p_mid, s_mid;
  wire [1:0] n_sel;
  assign p_kind = d;
  assign n_sel = {d, d};
  assign p_two = d;
  assign p_mid = d;
  str_kind u_kind (
      .pad(p_kind),
      .seen(s_kind)
  );
  str_sel u_sel (
      .pad(n_sel[1]),
      .seen(s_sel)
  );
  two_weak u_two (
      .pad(p_two),
      .seen(s_two)
  );
  mid u_mid (
      .pad(p_mid),
      .seen(s_mid)
  );
  // Test: connections other than to whole nets, across which strengths are not kept
  wire [3:0] n_hi, n_lo;
  wire [15:0] n_wide;
  wire [7:0] n_arr[2];
  ifc_cat u_cat (
      .clk(clk),
      .data({n_hi, n_lo})
  );
  ifc_psel u_psel (
      .clk(clk),
      .data(n_wide[11:4])
  );
  sink u_sink (.in_data());
  ifc_hier u_hier (
      .clk(clk),
      .data(u_sink.in_data[1])
  );
  ifc_arr u_arr (
      .clk(clk),
      .data(n_arr)
  );
  wire [1:0] n_bit;
  weak_inout u_weak (n_bit[0]);
  bit_leaf u_bit (
      n_bit[0],
      d
  );
  holder u_holder ();
  xref_leaf u_xref (
      u_holder.n,
      d
  );
  // Test: a variable connected two and three levels up
  logic [3:0] v_up2, v_up3;
  up2 u_up2 (
      .clk(clk),
      .b(v_up2)
  );
  up3 u_up3 (
      .clk(clk),
      .b(v_up3)
  );
  // Test: a port driving a part of a net another of whose bits its parent's port drives
  part_holder u_part_holder ();
  part_mid u_part_mid (.b(u_part_holder.w));
  // Test: a port of an unpacked type, one instance connected and one open
  wire [3:0] n_arr_leaf[2];
  arr_leaf u_arr_leaf (.a(n_arr_leaf));
  arr_leaf u_arr_open (.a());
  // Test: a port of a packed structure type with a driver of high impedance, on a vector net
  wire [7:0] n_struct;
  assign n_struct = d ? 'z : 8'hc3;
  struct_leaf u_struct (
      .p(n_struct),
      .e(d)
  );
  // Test: a port declared as a wired-and net, on a wire
  wire [7:0] n_wand;
  logic [7:0] q_wand = 8'h0f;
  assign n_wand = q_wand;
  wand_port u_wand (
      .a(n_wand),
      .s(8'hff)
  );
  // Test: a driver of a strength of a port no instance connects
  open_weak u_open_weak (.p());
  // Test: a top-level port driven whole by a continuous assignment
  assign top_whole = d;
  // Test: another instance drives a bit of the whole net weakly, directly and through ports
  wire [1:0] n_whole;
  weak_bit_src u_weak_whole (n_whole[0]);
  whole_leaf u_whole (
      n_whole,
      {d, d}
  );
  wire [1:0] n_chain;
  weak_bit_src u_weak_chain (n_chain[0]);
  chain_mid u_chain (
      n_chain[0],
      d
  );
  wire [1:0] n_chain3;
  weak_bit_src u_weak_chain3 (n_chain3[1]);
  chain_mid3 u_chain3 (
      n_chain3[1],
      d
  );
  // Test: forces of the connection, of a port in between, and of a net two levels up
  wire n_force;
  force_mid u_force (
      n_force,
      d
  );
  wire n_force2;
  force_leaf2 u_force2 (
      n_force2,
      d
  );
  initial begin
    force u_force.p = 1'b0;
    force n_force2 = 1'b0;
    #1;
    release u_force.p;
    release n_force2;
    force n_force = 1'b1;
    #1;
    release n_force;
  end
  wire [1:0] p_bound;
  wire p_pulled;
  assign p_pulled = d;
  bound_dut u_bound (
      .p(p_bound),
      .strong_d(d)
  );
  pulled u_pulled (
      .p(p_pulled),
      .d(d)
  );
  ud_tri u_ud_tri (
      .x(),
      .d(d)
  );
  // verilator lint_off PINMISSING
  ud_tri u_ud_omit (.d(d));
  // verilator lint_on PINMISSING
  ud_strong u_ud_strong (
      .x(),
      .d(d)
  );
  wire [7:0] n_dflt, n_dflt_both;
  dflt_conn u_dflt_conn (
      .clk(clk),
      .data(n_dflt)
  );
  dflt_omit u_dflt_omit (.clk(clk));
  dflt_both u_dflt_both_conn (
      .clk(clk),
      .data(n_dflt_both)
  );
  dflt_both u_dflt_both_omit (.clk(clk));
  // Test: a clocking block output given a z, on a net with another driver
  wire [7:0] n_zdrive;
  assign n_zdrive = top_data[1] ? 8'h33 : 8'hzz;
  ifc_zdrive u_zdrive (
      .clk(clk),
      .data(n_zdrive)
  );
  initial begin
    @(posedge clk);
    u_zdrive.cb.data <= 'z;
  end
  // Test: a clocking block output given a z of a parameter, on a net with another driver
  wire [7:0] n_pzdrive;
  assign n_pzdrive = top_data[1] ? 8'h33 : 8'hzz;
  ifc_pzdrive u_pzdrive (
      .clk(clk),
      .data(n_pzdrive)
  );
  localparam logic [7:0] ZP = 'z;
  initial begin
    @(posedge clk);
    u_pzdrive.cb.data <= ZP;
  end
  // Test: a clocking block output given a z through a virtual interface only, and given a z of a
  // parameter through a virtual interface of a modport
  wire [7:0] n_vzdrive;
  assign n_vzdrive = top_data[1] ? 8'h33 : 8'hzz;
  ifc_vzdrive u_vzdrive (
      .clk(clk),
      .data(n_vzdrive)
  );
  virtual ifc_vzdrive vif_vzdrive = u_vzdrive;
  wire [7:0] n_mzdrive;
  assign n_mzdrive = top_data[1] ? 8'h33 : 8'hzz;
  ifc_mzdrive u_mzdrive (
      .clk(clk),
      .data(n_mzdrive)
  );
  virtual ifc_mzdrive.tx vif_mzdrive = u_mzdrive;
  initial begin
    @(posedge clk);
    vif_vzdrive.cb.data <= 'z;
    vif_mzdrive.cb.data <= ZP;
  end
  // Test: through virtual interfaces, a clocking block output given a z in a condition or a
  // concatenation, a clocking block inout given a z, and an output given a z from a class
  wire [7:0] n_czdrive;
  assign n_czdrive = top_data[1] ? 8'h33 : 8'hzz;
  ifc_czdrive u_czdrive (
      .clk(clk),
      .data(n_czdrive)
  );
  virtual ifc_czdrive vif_czdrive = u_czdrive;
  wire [7:0] n_izdrive;
  assign n_izdrive = top_data[1] ? 8'h33 : 8'hzz;
  ifc_izdrive u_izdrive (
      .clk(clk),
      .data(n_izdrive)
  );
  virtual ifc_izdrive vif_izdrive = u_izdrive;
  wire [7:0] n_kzdrive;
  assign n_kzdrive = top_data[1] ? 8'h33 : 8'hzz;
  ifc_kzdrive u_kzdrive (
      .clk(clk),
      .data(n_kzdrive)
  );
  kz_driver kz;
  initial begin
    kz = new;
    kz.vif = u_kzdrive;
    @(posedge clk);
    vif_czdrive.cb.data <= top_data[0] ? 'z : 8'h5a;
    vif_izdrive.cb.data <= 'z;
    kz.drive();
    @(posedge clk);
    vif_czdrive.cb.data <= {4'bzzzz, top_data[3:0]};
  end
  // Test: a net of a packed array whose bits are numbered otherwise than the port's
  wire [2:1][3:0] n_ranged;
  ranged u_ranged (
      .p(n_ranged),
      .d(top_data[7:0])
  );
  // Test: a port driven in part, left open, and connected to a net no other driver drives
  part_open u_part_open (
      .p(),
      .d(d)
  );
  wire [3:0] n_part;
  part_conn u_part_conn (
      .p(n_part),
      .d(d)
  );
endmodule
