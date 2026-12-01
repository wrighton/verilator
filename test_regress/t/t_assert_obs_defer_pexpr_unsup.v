// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  int cyc;

  assert property (@(posedge clk) (cyc != 2) until (cyc == 99))
  else begin
    assert #0 (cyc != 3);
  end

  cover property (@(posedge clk) (cyc == 2) until (cyc == 3)) begin
    assert #0 (cyc != 4);
  end
endmodule
