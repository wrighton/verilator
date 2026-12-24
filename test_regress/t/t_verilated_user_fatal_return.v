// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  class Cls;
    int value;
  endclass

  int cyc = 0;
  Cls obj;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 3) $display("Value %0d", obj.value);
    if (cyc == 5) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
