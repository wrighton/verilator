// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// std::randomize() outside any process draws from its own generator, which the draws of another
// model do not perturb (IEEE 1800-2023 18.14)
module t (
    input clk,
    output int x
);
  always @(posedge clk) void'(std::randomize(x));
endmodule
