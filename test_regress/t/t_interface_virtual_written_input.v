// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An input port its interface's clocking block drives, of instances a virtual interface
// reaches, tied off, connected to a net, or left unconnected: the drive of each instance,
// resolved with its connection, reaches the instance and the net

interface ifc (
    input logic clk,
    input logic [5:0] data
);
  clocking cb @(posedge clk);
    // Driving the input port in its interface is the behavior under test
    // verilator lint_off ASSIGNIN
    output data;
  // verilator lint_on ASSIGNIN
  endclocking
endinterface

// The same with a continuous drive, of a net pulled down or up outside, which a strong drive
// overrides and a weak one does not
interface lane (
    input bit en,
    input bit d,
    input wire q
);
  // Driving the input port in its interface is the behavior under test
  // verilator lint_off ASSIGNIN
  assign q = en ? d : 1'bz;
  // verilator lint_on ASSIGNIN
endinterface

interface weak_lane (
    input bit en,
    input bit d,
    input wire q
);
  // Driving the input port in its interface is the behavior under test
  // verilator lint_off ASSIGNIN
  assign (weak0, weak1) q = en ? d : 1'bz;
  // verilator lint_on ASSIGNIN
endinterface

class Drv;
  virtual ifc vif;
  virtual lane lvif;
  virtual weak_lane wvif;
endclass

module t;
  logic clk = 0;
  wire [5:0] w;
  ifc i0 (
      .clk(clk),
      .data('0)
  );
  ifc i1 (
      .clk(clk),
      .data(w)
  );
  ifc i2 (
      .clk(clk),
      .data()
  );
  Drv d;

  bit en = 0, val = 0;
  wire pw, pu, ww;
  pulldown (pw);
  pullup (pu);
  pulldown (ww);
  lane l0 (
      .en(en),
      .d(val),
      .q(pw)
  );
  lane l1 (
      .en(1'b0),
      .d(1'b0),
      .q(1'b0)
  );
  lane l2 (
      .en(en),
      .d(val),
      .q(pu)
  );
  weak_lane k0 (
      .en(en),
      .d(val),
      .q(ww)
  );
  weak_lane k1 (
      .en(1'b0),
      .d(1'b0),
      .q(1'b0)
  );

  always #5 clk = ~clk;

  initial begin
    d = new;
    d.vif = i1;
    @(posedge clk);
    d.vif.cb.data <= 6'h2a;
    @(posedge clk);
    @(negedge clk);
    `checkh(i1.data, 6'h2a);
    `checkh(d.vif.data, 6'h2a);
    `checkh(w, 6'h2a);
    `checkh(i0.data, 6'h00);
    d.vif = i2;
    d.vif.cb.data <= 6'h15;
    @(posedge clk);
    @(negedge clk);
    `checkh(i2.data, 6'h15);
    `checkh(i1.data, 6'h2a);
    `checkh(i0.data, 6'h00);
    d.lvif = l0;
    d.wvif = k0;
    en = 1;
    val = 1;
    #1;
    `checkh(pw, 1'b1);
    `checkh(d.lvif.q, 1'b1);
    `checkh(ww, 1'b0);
    `checkh(d.wvif.q, 1'b0);
    val = 0;
    #1;
    `checkh(pw, 1'b0);
    `checkh(d.lvif.q, 1'b0);
    en = 0;
    val = 1;
    #1;
    `checkh(pw, 1'b0);
    `checkh(d.lvif.q, 1'b0);
    `checkh(ww, 1'b0);
    d.lvif = l2;
    `checkh(pu, 1'b1);
    `checkh(d.lvif.q, 1'b1);
    en = 1;
    val = 0;
    #1;
    `checkh(pu, 1'b0);
    `checkh(d.lvif.q, 1'b0);
    en = 0;
    #1;
    `checkh(pu, 1'b1);
    `checkh(d.lvif.q, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
