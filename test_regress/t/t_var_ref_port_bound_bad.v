// DESCRIPTION: Verilator: Verilog Test module
//
// A ref port connected to something other than a variable is an error
// (IEEE 1800-2023 23.3.3.2), reported once even if it is also a queue of
// another bound.
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module sub (
    ref int r[$:1]
);
endmodule

module t;
  typedef int q4_t[$:4];
  q4_t q4;
  function automatic q4_t get_q();
    return q4;
  endfunction
  wire int qn[$:4];
  sub f (.r(get_q()));  // Function result
  sub n (.r(qn));  // Net
endmodule
