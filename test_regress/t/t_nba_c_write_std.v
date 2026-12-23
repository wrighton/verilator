// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0


module t (
    input clk
);
  logic rst_n = 1;
  int cyc = 0;
  int q  /*verilator public_flat_rw*/ = 0;
  semaphore sem = new(1);  // Its methods have $c, which does not write 'q'

  always @(posedge clk or negedge rst_n) q <= q + 1;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (sem.try_get() != 0) sem.put();
    if (cyc == 5) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
