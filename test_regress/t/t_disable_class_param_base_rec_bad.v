// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Cls #(
    int N = 0
) extends Cls #(N);
  task kill();
    disable nosuch;
  endtask
endclass

module t;
  Cls #(1) c;
endmodule
