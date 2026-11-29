// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A match item assigning a local variable an impure value, or a value reading a variable the
// same or a later assignment of the item assigns, still warns of the side effect

module t (
    input clk
);
  int cyc = 0;
  int calls = 0;
  function automatic bit next_bit();
    ++calls;
    return 1'b1;
  endfunction
  always @(posedge clk) cyc <= cyc + 1;
  property p;
    bit v;
    @(posedge clk) cyc == 1 |=> (cyc == 2, v = next_bit()) ##1 (cyc == 3 && v);
  endproperty
  assert property (p);
  property p_self;
    int v;
    @(posedge clk) cyc == 1 |=> (cyc == 2, v = 1) ##1 (cyc == 3, v = v + 1) ##1 (v == 2);
  endproperty
  assert property (p_self);
  property p_cycle;
    int v;
    int w;
    @(posedge clk) cyc == 1 |=> (cyc == 2, v = 1) ##1 (cyc == 3, w = v + 1, v = w) ##1 (v == 2);
  endproperty
  assert property (p_cycle);
endmodule
