// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  logic a, b;
  // An action that waits, of a strong property, also runs at the end of simulation
  assert property (@(posedge clk) a s_until b)
  else begin
    #1 $display("failed");
  end
  // Of a weak one it does not
  assert property (@(posedge clk) a until b)
  else begin
    #1 $display("failed");
  end
endmodule
