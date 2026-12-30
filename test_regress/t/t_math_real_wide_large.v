// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

import "DPI-C" function int words_overwritten(
  input int width,
  input real value
);

module t;

  // No size of the real writes words above the target
  initial begin
    for (int exponent = 0; exponent < 320; ++exponent) begin
      `checkd(words_overwritten(65, 1.75 * 2.0 ** exponent), 0);
      `checkd(words_overwritten(96, -1.75 * 2.0 ** exponent), 0);
      `checkd(words_overwritten(100, 1.75 * 2.0 ** exponent), 0);
      `checkd(words_overwritten(256, 1.75 * 2.0 ** exponent), 0);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
