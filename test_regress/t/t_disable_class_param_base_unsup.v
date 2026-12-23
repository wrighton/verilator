// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Base #(
    int K = 0
);
  task run();
    #1;
  endtask
endclass

class Derived #(
    type T = Base #(1)
) extends T;
  task kill();
    disable run;
  endtask
endclass

module t;
  initial begin
    automatic Derived #(Base #(4)) d = new;
    d.kill();
  end
endmodule
