// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module sub (
    input fire,
    input sample,
    output logic out
);
  event e;
  always @(posedge fire) ->e;
  always @(posedge sample) out = e.triggered;
endmodule

module t;
endmodule
