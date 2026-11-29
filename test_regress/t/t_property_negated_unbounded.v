// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// 'not p' succeeds only when p fails (IEEE 1800-2023 16.12.3); an implication whose consequent
// waits without bound for a match cannot fail, so its negation never passes, while each attempt
// with a false antecedent fails it
module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  logic b = 0, b2 = 0, c = 0, d = 0;

  // An attempt with b every 8 ticks, which c meets 3 ticks later until tick 40, so at most one
  // attempt waits at a time
  always @(posedge clk) begin
    cyc <= cyc + 1;
    b <= (cyc % 8) == 0;
    b2 <= (cyc % 8) <= 1;
    c <= (cyc % 8) == 3 && cyc < 40;
    if (cyc == 60) $finish;
  end

  int pass1 = 0, fail1 = 0;
  assert property (@(posedge clk) not (b |-> ##[1:$] c)) ++pass1;
  else ++fail1;
  int pass2 = 0, fail2 = 0;
  assert property (@(posedge clk) not (b |-> ##[2:$] c)) ++pass2;
  else ++fail2;
  int pass3 = 0, fail3 = 0;
  assert property (@(posedge clk) not (b |-> ##[1:$] d)) ++pass3;
  else ++fail3;
  int pass4 = 0, fail4 = 0;
  assert property (@(posedge clk) not (##[1:$] c)) ++pass4;
  else ++fail4;
  // Two attempts matching on one tick fail once, the per-tick limit of the NFA (each fails,
  // IEEE 1800-2023 16.14.1, so 10 attempts matching on 5 ticks would fail 10 times)
  int pass7 = 0, fail7 = 0;
  assert property (@(posedge clk) not (b2 |-> ##[1:$] c)) ++pass7;
  else ++fail7;
  // Bounded controls, which fail p, so pass
  int pass5 = 0, fail5 = 0;
  assert property (@(posedge clk) not (b |-> ##[1:3] c)) ++pass5;
  else ++fail5;
  int pass6 = 0, fail6 = 0;
  assert property (@(posedge clk) not (b |-> ##[4:6] c)) ++pass6;
  else ++fail6;

  final begin
    `checkd(pass1, 0);
    `checkd(fail1, 58);
    `checkd(pass2, 0);
    `checkd(fail2, 58);
    `checkd(pass3, 0);
    `checkd(fail3, 53);
    `checkd(pass4, 0);
    // Not fail4: attempts matching on one tick fail together once
    `checkd(pass7, 0);
    `checkd(fail7, 50);
    `checkd(pass5, 3);
    `checkd(fail5, 58);
    `checkd(pass6, 7);
    `checkd(fail6, 53);
    $write("*-* All Finished *-*\n");
  end
endmodule
