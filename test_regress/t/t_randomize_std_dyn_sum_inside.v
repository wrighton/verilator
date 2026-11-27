// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  // Randomizes a new array on each call, and returns the sum of the upper halves of its elements
  function automatic int upper_halves(int length);
    byte unsigned pieces[];
    int total;
    int ok;
    pieces = new[length];
    ok = std::randomize(pieces) with {
      pieces.sum() with (int'(item[7:4])) inside {[3 * length - 1 : 3 * length + 1]};
    };
    `checkd(ok, 1);
    `checkd(pieces.size(), length);
    total = 0;
    foreach (pieces[i]) total += int'(pieces[i]) / 16;
    return total;
  endfunction

  initial begin
    for (int n = 0; n < 12; ++n) begin
      automatic int length = n % 2 == 0 ? 5 : 37;
      automatic int off = upper_halves(length) - 3 * length;
      `checkd(off >= -1 && off <= 1, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
