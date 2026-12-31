// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Cls;
  int x = 5;
  function int getx();
    return x;
  endfunction
endclass

module t;
  timeunit 1ns;
  timeprecision 1ps;

  bit clk = 0;
  initial begin
    #0 clk = 1;
    // Time 0 only when rounded to the time unit
    #0.1 clk = 0;
    #0.1 clk = 1;
  end

  // Never set, so an error at any later time
  Cls h;
  always @(posedge clk) $display("sampled=%0d", $sampled(h.getx()));

  initial #10 $finish;
endmodule
