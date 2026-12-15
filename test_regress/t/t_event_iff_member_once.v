// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An iff condition with a side effect that also reads through a class handle or a virtual
// interface is evaluated once for each occurrence of its event (IEEE 1800-2023 9.4.2.3).

interface ifc;
  logic en = 1'b1;
endinterface

module t;
  typedef int q_t[$];

  function automatic q_t count();
    for (int i = 0; i < 100; ++i) count.push_back(i);
  endfunction

  class Holder;
    bit v = 1'b1;
  endclass

  logic clk = 1'b0;
  Holder holder = new;
  ifc i ();
  virtual ifc vi = i;
  q_t qObj = count();
  q_t qVif = count();
  int obj = 0;
  int vif = 0;

  // Each condition pops a queue to count its evaluations, a side effect, which warns
  // verilator lint_off SIDEEFFECT
  always @(posedge clk iff (qObj.pop_front() >= 0) && holder.v) obj = obj + 1;
  always @(posedge clk iff (qVif.pop_front() >= 0) && vi.en) vif = vif + 1;
  // verilator lint_on SIDEEFFECT

  initial begin
    repeat (3) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
    end
    #1;
    `checkd(100 - qObj.size(), 3);
    `checkd(100 - qVif.size(), 3);
    `checkd(obj, 3);
    `checkd(vif, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
