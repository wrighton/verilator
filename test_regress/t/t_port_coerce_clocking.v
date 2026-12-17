// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A clocking block output, or inout, or a continuous assignment, driving an input net port
// connected to whole nets coerces the port to inout (IEEE 1800-2023 23.3.3.1), so the drive
// reaches the nets, with no ASSIGNIN

typedef struct packed {
  logic [3:0] hi;
  logic [3:0] lo;
} pkt_t;
typedef enum logic [7:0] {
  E00 = 8'h00,
  E5A = 8'h5a
} e_t;

interface ifc (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
  modport tx(clocking cb);
endinterface

interface ifc_wire (
    input logic clk,
    input wire logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_pkt (
    input logic clk,
    input pkt_t data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_enum (
    input logic clk,
    input e_t data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_io (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    inout data;
  endclocking
endinterface

// Referenced only by a virtual interface type, with no instance
interface ifc_none (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

class holder;
  virtual ifc_none vif;
endclass

// A continuous assignment of no strength driving an input net port no instance connects
module sub_open (
    input wire p,
    input logic d,
    output logic r
);
  assign p = d;
  assign r = p;
endmodule

// The same in an interface referenced only by a virtual interface type
interface ifc_assign_none (
    input wire sig
);
  logic d = 1'b1;
  assign sig = d;
endinterface

// A gate primitive of no strength driving an input net port
module sub_gate (
    input wire p,
    input logic d
);
  buf g (p, d);
endmodule

// A continuous assignment driving an input port declared as a tri net
module sub_tri (
    input tri [7:0] p,
    input logic [7:0] d
);
  assign p = d;
endmodule

// A port connected to a value made from a net, which does not drive the net, driven inside
module sink_val (
    input wire [7:0] x,
    input wire [7:0] d
);
  // verilator lint_off ASSIGNIN
  assign x = d;
  // verilator lint_on ASSIGNIN
endmodule

// A port connected to a concatenation of a net and a variable, which does not drive the net,
// driven inside
module sink_cat (
    input wire [8:0] x,
    input wire [8:0] d
);
  // verilator lint_off ASSIGNIN
  assign x = d;
  // verilator lint_on ASSIGNIN
endmodule

// A port only reading its connection
module reader (
    input wire q
);
endmodule

// A port no instance leaves unconnected, of a module whose unconnected inputs are pulled
`unconnected_drive pull1
module ud_conn (
    input wire x,
    input logic d
);
  assign x = d;
endmodule
`nounconnected_drive

// A pull, the only driver of an input net port
module sub_pull (
    input wire p,
    output logic r
);
  pullup (p);
  assign r = p;
endmodule

module t;
  logic clk = 1'b0;
  always #5 clk = ~clk;

  // Test: a whole net
  wire [7:0] n_net;
  ifc u_net (
      .clk(clk),
      .data(n_net)
  );
  // Test: a net also read, as part of a value, by a port of another instance
  sink_val u_sink_val (
      .x(n_net ^ 8'h0f),
      .d(8'h33)
  );
  // Test: a net also read by an instance of a port another instance of which reads a forced net
  wire n_forced;
  reader u_rd_forced (n_forced);
  wire n_rd;
  logic d_rd = 1'b0;
  sub_gate u_rd_drv (
      .p(n_rd),
      .d(d_rd)
  );
  reader u_rd (n_rd);
  initial begin
    #1;
    force n_forced = 1'b1;
    #1;
    release n_forced;
  end
  // Test: a port connected, of a module whose unconnected inputs are pulled
  wire n_ud;
  logic d_ud = 1'b0;
  ud_conn u_ud (
      .x(n_ud),
      .d(d_ud)
  );
  // Test: a net also in a replication connected to a port of another instance
  sink_cat u_sink_rep (
      .x({9{n_rd}}),
      .d(9'h0aa)
  );
  // Test: a net also read through an operator by a pulled port of another instance
  wire n_not;
  logic d_not = 1'b1;
  sub_gate u_not_drv (
      .p(n_not),
      .d(d_not)
  );
  sub_pull u_not_pull (
      .p(~n_not),
      .r()
  );
  // Test: a net also in a concatenation with a variable connected to a port of another instance
  logic v_cat = 1'b1;
  sink_cat u_sink_cat (
      .x({n_net, v_cat}),
      .d(9'h0cc)
  );
  // Test: a port declared as a wire
  wire [7:0] n_wire;
  ifc_wire u_wire (
      .clk(clk),
      .data(n_wire)
  );
  // Test: a packed structure
  wire pkt_t n_pkt;
  ifc_pkt u_pkt (
      .clk(clk),
      .data(n_pkt)
  );
  // Test: an enumeration
  wire e_t n_enum;
  ifc_enum u_enum (
      .clk(clk),
      .data(n_enum)
  );
  // Test: an inout clocking item
  wire [7:0] n_io;
  ifc_io u_io (
      .clk(clk),
      .data(n_io)
  );
  // Test: a net with another driver, high impedance
  wire [7:0] n_z;
  logic z_en = 1'b0;
  assign n_z = z_en ? 8'h33 : 'z;
  ifc u_z (
      .clk(clk),
      .data(n_z)
  );
  // Test: a net two interfaces connect to, one driving
  wire [7:0] n_two;
  ifc u_two_a (
      .clk(clk),
      .data(n_two)
  );
  ifc u_two_b (
      .clk(clk),
      .data(n_two)
  );
  // Test: no connection
  ifc u_open (
      .clk(clk),
      .data()
  );
  // Test: driven through a virtual interface of a modport naming the clocking block
  wire [7:0] n_vif;
  ifc u_vif (
      .clk(clk),
      .data(n_vif)
  );
  virtual ifc.tx vif;
  // Test: an interface with no instance, referenced only by a virtual interface type
  holder h;

  initial begin
    h = new;
    vif = u_vif;
    @(u_net.cb);
    u_net.cb.data <= 8'h5a;
    u_wire.cb.data <= 8'h5a;
    u_pkt.cb.data <= pkt_t'(8'h5a);
    u_enum.cb.data <= E5A;
    u_io.cb.data <= 8'h5a;
    u_z.cb.data <= 8'h5a;
    u_two_a.cb.data <= 8'h5a;
    u_open.cb.data <= 8'h5a;
    vif.cb.data <= 8'h5a;
    @(u_net.cb);
    #1;
    `checkh(n_net, 8'h5a);
    `checkh(n_rd, 1'b0);
    `checkh(n_ud, 1'b0);
    `checkh(n_not, 1'b1);
    `checkh(n_wire, 8'h5a);
    `checkh(n_pkt, 8'h5a);
    `checkh(n_enum, E5A);
    `checkh(n_io, 8'h5a);
    `checkh(n_z, 8'h5a);
    `checkh(n_two, 8'h5a);
    `checkh(u_two_b.data, 8'h5a);
    `checkh(u_open.data, 8'h5a);
    `checkh(n_vif, 8'h5a);
    $write("*-* All Finished *-*\n");
    $finish;
  end

  // Test: a continuous assignment driving an input port no instance connects, or of an interface
  // with no instance, a gate primitive, a tri port, and a pull alone, with no ASSIGNIN
  logic d_open = 1'b1;
  logic r_open, r_pull;
  wire n_pull;
  virtual ifc_assign_none vif_assign;
  sub_open u_sub_open (
      .p(),
      .d(d_open),
      .r(r_open)
  );
  wire n_gate;
  sub_gate u_sub_gate (
      .p(n_gate),
      .d(d_open)
  );
  logic [7:0] d_tri = 8'h5a;
  wire [7:0] n_tri;
  sub_tri u_sub_tri (
      .p(n_tri),
      .d(d_tri)
  );
  sub_pull u_sub_pull (
      .p(n_pull),
      .r(r_pull)
  );
  initial begin
    #1;
    `checkh(r_open, 1'b1);
    `checkh(n_gate, 1'b1);
    `checkh(n_tri, 8'h5a);
    `checkh(r_pull, 1'b1);
    d_open = 1'b0;
    #1;
    `checkh(r_open, 1'b0);
    `checkh(n_gate, 1'b0);
  end
endmodule
