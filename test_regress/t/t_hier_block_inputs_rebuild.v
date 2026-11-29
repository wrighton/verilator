// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  int got;
  tbi_rebuild_blk u_blk (.got(got));

  always @(posedge clk) begin
    $display("got=%0d", got);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
