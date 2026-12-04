// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// NBAs to members of interfaces that are also written through a virtual interface, so all are
// committed by the global queue, which is sensitive to each edge of their clocked processes:
// posedge, negedge, and both edges of one clock, and the same edges again, which the merged
// sensitivities of the commit must all keep

interface bus_if;
  logic [7:0] d;
endinterface

class Drv;
  virtual bus_if vif;
  task poke(logic [7:0] v);
    vif.d <= v;
  endtask
endclass

module t;
  logic clk = 0;
  logic clk2 = 0;
  bus_if b_pos ();
  bus_if b_neg ();
  bus_if b_both ();
  bus_if b_pos2 ();
  bus_if b_neg2 ();
  bus_if b_other ();
  int n_pos = 0, n_neg = 0, n_both = 0, n_pos2 = 0, n_neg2 = 0, n_other = 0;

  always @(posedge clk) begin
    b_pos.d <= b_pos.d + 8'd1;
    ++n_pos;
  end
  always @(negedge clk) begin
    b_neg.d <= b_neg.d + 8'd1;
    ++n_neg;
  end
  always @(edge clk) begin
    b_both.d <= b_both.d + 8'd1;
    ++n_both;
  end
  always @(posedge clk) begin
    b_pos2.d <= b_pos2.d + 8'd2;
    ++n_pos2;
  end
  always @(negedge clk) begin
    b_neg2.d <= b_neg2.d + 8'd2;
    ++n_neg2;
  end
  always @(posedge clk2) begin
    b_other.d <= b_other.d + 8'd3;
    ++n_other;
  end

  initial begin
    Drv dv;
    dv = new;
    b_pos.d = 0;
    b_neg.d = 0;
    b_both.d = 0;
    b_pos2.d = 0;
    b_neg2.d = 0;
    b_other.d = 0;
    #1;
    // Each NBA updates its variable after the edge, and only then
    repeat (4) begin
      clk = 1;
      #1;
      `checkd(int'(b_pos.d), n_pos);
      `checkd(int'(b_pos2.d), 2 * n_pos2);
      `checkd(int'(b_both.d), n_both);
      `checkd(int'(b_neg.d), n_neg);
      clk = 0;
      #1;
      `checkd(int'(b_neg.d), n_neg);
      `checkd(int'(b_neg2.d), 2 * n_neg2);
      `checkd(int'(b_both.d), n_both);
      `checkd(int'(b_pos.d), n_pos);
    end
    clk2 = 1;
    #1;
    `checkd(int'(b_other.d), 3);
    `checkd(n_pos, 4);
    `checkd(n_neg, 4);
    `checkd(n_both, 8);
    // An update through the virtual interface is committed by the same queue
    dv.vif = b_other;
    dv.poke(8'd77);
    #1;
    `checkd(int'(b_other.d), 77);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
