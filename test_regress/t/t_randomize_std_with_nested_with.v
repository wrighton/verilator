// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Constraints of a std::randomize() with on its argument after an array reduction with a
// 'with' of its own, which reads the argument or not

module t;
  initial begin
    automatic int q[$] = '{3, 5, 7};
    automatic int x;
    automatic int randomize_result;
    repeat (10) begin
      randomize_result = std::randomize(x) with {
        q.sum() with (item) == 15;
        x inside {[0 : 9]};
      };
      `checkd(randomize_result, 1);
      if (x < 0 || x > 9) `stop;

      randomize_result = std::randomize(x) with {
        q.sum() with (int'(item == x)) == 0;
        x inside {[0 : 9]};
      };
      `checkd(randomize_result, 1);
      if (x inside {3, 5, 7} || x < 0 || x > 9) `stop;

      randomize_result = std::randomize(x) with {
        if (q.sum() with (item) > 10) x < 5;
        x >= 2;
      };
      `checkd(randomize_result, 1);
      if (x < 2 || x >= 5) `stop;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
