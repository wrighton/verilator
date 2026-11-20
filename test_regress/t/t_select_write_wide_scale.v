// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t #(
    parameter int N = 1
) (
    output logic [64*N-1:0] q
);
  typedef struct {logic [63:0] m[N];} s_t;
  s_t s;
  initial q = {>>{s}};
endmodule
