// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Base #(
    int K = 0
);
endclass

module t;
  if (1) begin : g_block
    initial #1;
  end

  class Derived extends Base #(2);
    task kill();
      disable g_block;
    endtask
  endclass

  initial begin
    automatic Derived d = new;
    d.kill();
  end
endmodule
