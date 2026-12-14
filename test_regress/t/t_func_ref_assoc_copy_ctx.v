// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
// verilog_format: on

// A missing associative array element read as a copy for a const ref argument is warned of once
// for each model, also of a design run in several simulation contexts or in one

module t;
  function automatic int peek(const ref int e);
    // verilator no_inline_task
    return e;
  endfunction
  function automatic int forward(const ref int aa[int]);
    // verilator no_inline_task
    return peek(aa[42]);
  endfunction
  int aa[int];
  initial begin
    repeat (2) if (forward(aa) != 0) `stop;
    $finish;
  end
endmodule
