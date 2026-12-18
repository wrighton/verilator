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

  // Of a sequence of a range of cycle delays, whose attempts are not one thread each
  wire q7 = cyc == 7;
  int gpasses = 0, gfails = 0;
  assert property (@(posedge clk) sync_accept_on (q3) (p ##[1:2] q7)) begin
    ++gpasses;
  end
  else begin
    ++gfails;
  end

  // Of properties of several threads an attempt, under an abort that never fires
  int apasses = 0, afails = 0;
  assert property (@(posedge clk) sync_accept_on (1'b0) (always p)) begin
    ++apasses;
  end
  else begin
    ++afails;
  end
  int lpasses = 0, lfails = 0;
  assert property (@(posedge clk) sync_accept_on (1'b0) (1'b1 ##[1:20] q7)) begin
    ++lpasses;
  end
  else begin
    ++lfails;
  end
  int xfails = 0;
  assert property (@(posedge clk) sync_accept_on (1'b0) (1'b1 ##[1:300] q7))
  else ++xfails;
  int bfails = 0;
  assert property (@(posedge clk) sync_accept_on (1'b0) (always[0: 2] p))
  else ++bfails;
  int tfails = 0;
  assert property (@(posedge clk) sync_accept_on (1'b0) (p throughout (1'b1 ##2 1'b1)))
  else ++tfails;

  // A negation of a sequence under such an abort fails once for each attempt accepted or
  // matching (IEEE 1800-2023 16.12.3)
  int nfails = 0;
  assert property (@(posedge clk) not (sync_accept_on (b) (p ##1 q3)))
  else ++nfails;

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
    `checkd(nfails, 4);
    // Accepted at 35, the attempts of 15 to 35; failing at 25 and twice at 65; passing at 75
    `checkd(gpasses, 4);
    `checkd(gfails, 3);
    // 'always p' never passes, and fails on the tick at 65 each of the 7 attempts in flight
    // there, of which 2 are counted under this abort, so only that it fails is checked
    `checkd(apasses, 0);
    if (afails == 0) `stop;
    // A range longer than the run never fails; of the attempts of 5 to 65, passing on the tick
    // at 75, 1 is counted, so only the failures are checked
    `checkd(xfails, 0);
    // The attempts of 5 to 65 pass on the tick at 75
    `checkd(lpasses, 7);
    `checkd(lfails, 0);
    // The attempts in flight on the tick at 65, of 45 to 65, fail there
    `checkd(bfails, 3);
    `checkd(tfails, 3);
    `checkd(hits, 1);
    `checkd(mfails, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
