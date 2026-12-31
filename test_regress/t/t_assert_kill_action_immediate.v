// DESCRIPTION: Verilator: Verilog Test module
//
// An $assertkill in the action block of an immediate assertion, in combinational logic or in a
// final block, is legal there and builds as any other statement does
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  localparam realtime HALF = 5;
  logic clk = 1'b0;
  logic a;
  int cyc = 0;
  always #HALF clk = ~clk;
  always_comb begin
    assert (a !== 1'b0) else $assertkill;
    cover (a === 1'b0) $assertkill;
  end
  always_ff @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 0) a <= 1'b1;
    if (cyc == 3) a <= 1'b0;
    if (cyc == 5) a <= 1'b1;
    if (cyc == 8) begin
      $info("PASSED");
      $finish;
    end
  end
  final begin
    assert (a) else $assertkill;
    cover (a) $assertkill;
  end
endmodule
