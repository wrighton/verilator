// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A synchronous abort of an until accepts or rejects each attempt waiting in it once, running
// its action once (IEEE 1800-2023 16.12.14, 16.14.1)

module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  // Ticks at 5, 15, ...: the abort fires on the ticks at 35 and 55, the right operand holds on
  // those at 35 and 85, the left one is low on that at 65
  wire p = cyc != 6;
  wire q = cyc == 3 || cyc == 8;
  wire b = cyc == 3 || cyc == 5;

  int passes = 0, fails = 0;
  assert property (@(posedge clk) sync_accept_on (b) (p s_until q)) begin
    ++passes;
  end
  else begin
    ++fails;
  end
  int wpasses = 0, wfails = 0;
  assert property (@(posedge clk) sync_accept_on (b) (p s_until_with q)) begin
    ++wpasses;
  end
  else begin
    ++wfails;
  end
  int upasses = 0, ufails = 0;
  assert property (@(posedge clk) sync_accept_on (b) (p until q)) begin
    ++upasses;
  end
  else begin
    ++ufails;
  end
  int rpasses = 0, rfails = 0;
  assert property (@(posedge clk) sync_reject_on (b) (p s_until q)) begin
    ++rpasses;
  end
  else begin
    ++rfails;
  end

  // A call attached to the end of a sequence runs at that end also where the abort accepts the
  // attempt there (IEEE 1800-2023 16.11)
  int hits = 0;
  function automatic void hit();
    ++hits;
  endfunction
  wire q3 = cyc == 3;
  // verilator lint_off SIDEEFFECT
  int mfails = 0;
  assert property (@(posedge clk) sync_accept_on (b) (p ##1 (q3, hit())))
  else ++mfails;
  // verilator lint_on SIDEEFFECT

  // Its negation fails once for each attempt accepted (IEEE 1800-2023 16.12.3)
  int npasses = 0, nfails = 0;
  assert property (@(posedge clk) not (sync_accept_on (b) (p s_until q))) begin
    ++npasses;
  end
  else begin
    ++nfails;
  end

  initial begin
    #90;
    // Accepted: the 4 attempts of the ticks at 5 to 35 at 35, those of 45 and 55 at 55; the
    // attempt of 65 fails at 65; those of 75 and 85 pass at 85
    `checkd(passes, 8);
    `checkd(fails, 1);
    `checkd(wpasses, 8);
    `checkd(wfails, 1);
    `checkd(upasses, 8);
    `checkd(ufails, 1);
    // Rejected at 35 and 55 instead
    `checkd(rpasses, 2);
    `checkd(rfails, 7);
    `checkd(npasses, 1);
    `checkd(nfails, 8);
    `checkd(hits, 1);
    `checkd(mfails, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
