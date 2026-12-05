// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A model with loops over associative arrays, whose loop variables are kept in the model
// (-fno-localize), saves and restores (--savable)
module t (
    input clk
);
  integer cyc = 0;
  int aa[int];
  int sum = 0;

  initial begin
    for (int i = 0; i < 40; ++i) aa[i * 3] = i;
    foreach (aa[k]) sum = sum + k;
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 1) begin
      if ($test$plusargs("save_restore") != 0) begin
        // Don't allow the restored model to run from time 0, it must run from a restore
        $write("%%Error: didn't really restore\n");
        `stop;
      end
    end
    if (cyc > 0 && cyc < 90) begin
      foreach (aa[k]) begin
        sum = sum + k;
        if (k == cyc) aa.delete(k - 3);
      end
    end
    if (cyc == 99) begin
      `checkd(sum, 175278);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
