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

// Updates of nonblocking assignments with intra-assignment delays all made before $finish: no
// storage of them is kept after it

module t;
  int q = 0;
  int r = 0;
  initial begin
    q <= #1 20;
    r <= #1 30;
    #2;
    $write("*-* All Finished *-*\n");
    $finish;
  end
  final begin
    `checkd(q, 20);
    `checkd(r, 30);
`ifdef VERILATOR
    begin
      int kept;
      kept = $c32("VlDelaySchedulerForTest::nbaFree()");
      `checkd(kept, 0);
    end
`endif
  end
endmodule
