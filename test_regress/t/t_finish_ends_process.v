// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A $finish ends its process (IEEE 1800-2023 20.2), so an error after it in the process,
// also after a loop, does not fail the run, whose final blocks run
module t;
  int n;
  initial begin
    #1;
    if (n == 0) begin
      if ($test$plusargs("loop")) begin
        repeat (3) begin
          ++n;
          if (n == 2) $finish;
          $display("loop %0d", n);
        end
        $display("Not reached after the loop");
      end
      else $finish;
    end
    $display("Not reached");
    $fatal(1, "Not reached");
  end
  final $display("Final n=%0d", n);
endmodule
