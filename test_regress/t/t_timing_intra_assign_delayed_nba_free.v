// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

`timescale 1ns / 1ps

// Updates of nonblocking assignments with intra-assignment delays due at many different times are
// each made when due; the storage of those made is not all kept

module t;
  int q = 0;
  int r = 0;
  int n = 0;
  always @(q) n = n + 1;
  initial begin
    for (int k = 1; k <= 1000; ++k) begin
      q <= #1000 k;
      r <= #1000 k;
      #1;
    end
    #1000;
    `checkd(q, 1000);
    `checkd(r, 1000);
    `checkd(n, 1000);
`ifdef VERILATOR
    begin
      int kept;
      kept = $c32("VlDelaySchedulerForTest::nbaFree()");
      `checkd(kept <= 8, 1'b1);
    end
`endif
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
