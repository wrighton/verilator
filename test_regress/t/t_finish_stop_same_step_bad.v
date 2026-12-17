// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An error of another process of the region of a $finish, whose order to it is not
// defined (IEEE 1800-2023 4.7), fails the run
module t;
  bit clk;
  initial #1 clk = 1;
  always @(posedge clk) $finish;
  always @(posedge clk) begin
    if ($test$plusargs("fatal")) begin
      $fatal(1, "Intentional error");
    end
    else if ($test$plusargs("assert")) begin
      assert (0);
    end
    else begin
      $stop;
    end
  end
endmodule
