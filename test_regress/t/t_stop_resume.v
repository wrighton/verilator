// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Without a fatal error on $stop, a $stop after another one is not reported until the harness
// resumes the run, or until final (see the .cpp)
module t (
    input bit clk
);
  initial begin
    $stop;
    $stop;
  end
  always @(posedge clk) $stop;
  final $stop;
endmodule
