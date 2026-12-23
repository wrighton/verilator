// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Base #(
    int K = 0
);
  int v;
endclass

class Derived extends Base #(3);
  task kill();
    disable nosuch;
    disable v;
  endtask
endclass

module t;
  initial begin
    automatic Derived d = new;
    d.kill();
  end
endmodule
