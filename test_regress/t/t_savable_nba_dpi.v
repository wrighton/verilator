// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A nonblocking update made by a DPI export between evaluations is pending at a save (--savable),
// which does not store it
module t (
    input clk,
    output int o
);
  int data[4];
  // Updated in a loop of a varying count, through a queue of nonblocking updates of its own,
  // which each evaluation drains
  int count = 0;
  int sums[4];
  always @(posedge clk) begin
    for (int i = 0; i < count; ++i) sums[i] <= sums[i] + data[i];
    count <= count == 3 ? 0 : count + 1;
  end
  assign o = sums[count[1:0]];

  export "DPI-C" task set_data;
  task set_data(input int i, input int v);
    data[i] <= v;
  endtask

  export "DPI-C" function get_data;
  function int get_data(input int i);
    return data[i];
  endfunction
endmodule
