// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A clocking block output, or inout, driving an input net port of its interface coerces the port
// to inout (IEEE 1800-2023 23.3.3.1), so the drive reaches the net the port connects to, with no
// ASSIGNIN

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

interface ifc_arr (
    input logic clk,
    input logic [7:0] data[2]
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

// Not coerced, as connected to an element of an unpacked array, but driving it
interface ifc_hier (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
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

module sink (
    input logic [7:0] in_data[2]
);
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
  // Test: a concatenation of nets
  wire [3:0] n_hi, n_lo;
  ifc u_cat (
      .clk(clk),
      .data({n_hi, n_lo})
  );
  // Test: a part-select of a net
  wire [15:0] n_wide;
  ifc u_sel (
      .clk(clk),
      .data(n_wide[11:4])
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
  // Test: an unpacked array
  wire [7:0] n_arr[2];
  ifc_arr u_arr (
      .clk(clk),
      .data(n_arr)
  );
  // Test: an element of an input port of another instance, by a hierarchical reference
  sink u_sink (.in_data());
  ifc_hier u_hier (
      .clk(clk),
      .data(u_sink.in_data[1])
  );
  // Test: an interface with no instance, referenced only by a virtual interface type
  holder h;

  initial begin
    h = new;
    vif = u_vif;
    @(u_net.cb);
    u_net.cb.data <= 8'h5a;
    u_cat.cb.data <= 8'h5a;
    u_sel.cb.data <= 8'h5a;
    u_wire.cb.data <= 8'h5a;
    u_pkt.cb.data <= pkt_t'(8'h5a);
    u_enum.cb.data <= E5A;
    u_io.cb.data <= 8'h5a;
    u_z.cb.data <= 8'h5a;
    u_two_a.cb.data <= 8'h5a;
    u_open.cb.data <= 8'h5a;
    vif.cb.data <= 8'h5a;
    u_arr.cb.data <= '{8'h5a, 8'ha5};
    u_hier.cb.data <= 8'h5a;
    @(u_net.cb);
    #1;
    `checkh(n_net, 8'h5a);
    `checkh({n_hi, n_lo}, 8'h5a);
    `checkh(n_wide[11:4], 8'h5a);
    `checkh(n_wire, 8'h5a);
    `checkh(n_pkt, 8'h5a);
    `checkh(n_enum, E5A);
    `checkh(n_io, 8'h5a);
    `checkh(n_z, 8'h5a);
    `checkh(n_two, 8'h5a);
    `checkh(u_two_b.data, 8'h5a);
    `checkh(u_open.data, 8'h5a);
    `checkh(n_vif, 8'h5a);
    `checkh(n_arr[0], 8'h5a);
    `checkh(n_arr[1], 8'ha5);
    `checkh(u_sink.in_data[1], 8'h5a);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
