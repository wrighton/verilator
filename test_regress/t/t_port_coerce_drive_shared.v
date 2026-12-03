// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Input net ports of interfaces bound into a module, written through clocking blocks and
// connected to an input of it that nothing else drives: one, two of which one is written, and
// two both written, at different times; and two bound into a module and into its child, the
// child's connected through the child's input the module's input connects

interface ifc (
    input logic clk,
    input logic vld
);
  clocking cb @(posedge clk);
    output vld;
  endclocking
endinterface

module dut1 (
    input logic clk,
    input logic req,
    output logic resp
);
  always_ff @(posedge clk) resp <= req;
endmodule

module dut2 (
    input logic clk,
    input logic req,
    output logic resp
);
  always_ff @(posedge clk) resp <= req;
endmodule

module dut3 (
    input logic clk,
    input logic req,
    output logic resp
);
  always_ff @(posedge clk) resp <= req;
endmodule

interface harness1;
  ifc i (
      .clk(dut1.clk),
      .vld(dut1.req)
  );
endinterface

interface harness2a;
  ifc i (
      .clk(dut2.clk),
      .vld(dut2.req)
  );
endinterface

interface harness2b;
  ifc i (
      .clk(dut2.clk),
      .vld(dut2.req)
  );
endinterface

interface harness3a;
  ifc i (
      .clk(dut3.clk),
      .vld(dut3.req)
  );
endinterface

interface harness3b;
  ifc i (
      .clk(dut3.clk),
      .vld(dut3.req)
  );
endinterface

module dut4_leaf (
    input logic clk,
    input logic req,
    output logic resp
);
  always_ff @(posedge clk) resp <= req;
endmodule

module dut4 (
    input logic clk,
    input logic req,
    output logic resp
);
  dut4_leaf leaf (
      .clk(clk),
      .req(req),
      .resp(resp)
  );
endmodule

interface harness4;
  ifc i (
      .clk(dut4.clk),
      .vld(dut4.req)
  );
endinterface

interface harness4_leaf;
  ifc i (
      .clk(dut4_leaf.clk),
      .vld(dut4_leaf.req)
  );
endinterface

bind dut1 harness1 h1 ();
bind dut2 harness2a h2a ();
bind dut2 harness2b h2b ();
bind dut3 harness3a h3a ();
bind dut3 harness3b h3b ();
bind dut4 harness4 h4 ();
bind dut4_leaf harness4_leaf h4l ();

class Drv;
  virtual ifc vif;
  task drive(logic value);
    @(vif.cb);
    vif.cb.vld <= value;
    @(vif.cb);
  endtask
endclass

module t;
  logic clk = 0;
  always #5 clk = ~clk;
  dut1 d1 (
      .clk(clk),
      .req(),
      .resp()
  );
  dut2 d2 (
      .clk(clk),
      .req(),
      .resp()
  );
  dut3 d3 (
      .clk(clk),
      .req(),
      .resp()
  );
  dut4 d4 (
      .clk(clk),
      .req(),
      .resp()
  );

  initial begin
    automatic Drv drv1 = new;
    automatic Drv drv2 = new;
    automatic Drv drv3a = new;
    automatic Drv drv3b = new;
    automatic Drv drv4 = new;
    automatic Drv drv4l = new;
    drv1.vif = d1.h1.i;
    drv2.vif = d2.h2a.i;
    drv3a.vif = d3.h3a.i;
    drv3b.vif = d3.h3b.i;
    drv4.vif = d4.h4.i;
    drv4l.vif = d4.leaf.h4l.i;
    drv1.drive(1'b1);
    drv2.drive(1'b1);
    drv3a.drive(1'b1);
    repeat (2) @(posedge clk);
    `checkh({d1.req, d1.resp}, 2'b11);
    `checkh({d2.req, d2.resp}, 2'b11);
    // A port never written sees the net
    `checkh(d2.h2b.i.vld, 1'b1);
    `checkh({d3.req, d3.resp}, 2'b11);
    // A later write through another port is the net's value, which each port sees
    drv3b.drive(1'b0);
    repeat (2) @(posedge clk);
    `checkh({d3.req, d3.resp}, 2'b00);
    `checkh({d3.h3a.i.vld, d3.h3b.i.vld}, 2'b00);
    // Through the child's input, the child's port sees the net, and then drives it
    drv4.drive(1'b1);
    repeat (2) @(posedge clk);
    `checkh({d4.req, d4.leaf.req, d4.resp, d4.leaf.h4l.i.vld}, 4'b1111);
    drv4l.drive(1'b0);
    repeat (2) @(posedge clk);
    `checkh({d4.req, d4.leaf.req, d4.resp, d4.h4.i.vld, d4.leaf.h4l.i.vld}, 5'b00000);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
