// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  function automatic string fmts(string fmt, string s);
    return $sformatf(fmt, s);
  endfunction

  // A format with more codes than arguments cannot be folded, nor one that the fold cannot
  // format as the runtime does
  localparam string P = fmts("%x %x", "ab");
  localparam string Q = fmts("%5-d", "ab");
  localparam string R = fmts("%.5d", "ab");
  initial $display("%s %s %s", P, Q, R);
endmodule
