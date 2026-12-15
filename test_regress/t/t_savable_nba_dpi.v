// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A nonblocking assignment made by a DPI export between evaluations is pending at a save
// (--savable), which does not store it
module t;
  int data[4];

  export "DPI-C" task set_data;
  task set_data(input int i, input int v);
    data[i] <= v;
  endtask

  export "DPI-C" function get_data;
  function int get_data(input int i);
    return data[i];
  endfunction
endmodule
