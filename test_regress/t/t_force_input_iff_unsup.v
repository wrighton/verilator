// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// A force of an input port to a net a clocking block drives, on an event calling a function
// with side effects

interface iff_src_if (
    input bit clk
);
  int n;
  function automatic bit gate();
    ++n;
    return 1'b1;
  endfunction
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk iff gate());
    output sample;
  endclocking
endinterface

module iff_child (
    input wire [6:0] p
);
  initial #2.2 force p = t.s.d;
endmodule

module t;
  bit clk;
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  iff_child f (.p(bus));
  iff_src_if s (.clk(clk));
endmodule
