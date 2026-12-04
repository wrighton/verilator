// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
// verilog_format: on

// An attempt in flight keeps the pass and fail action controls of its start tick (IEEE 1800-2023
// 20.11), whichever lowering its property takes: attempt A starts on tick 7 with the actions on,
// which go off before tick 8, and attempt B on tick 12 under them, which go on again before tick
// 13. A runs its action, on the tick it completes, and B does not.
module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  wire a = cyc == 7 || cyc == 12;
  wire e = cyc == 7 || cyc == 12;
  wire d = cyc == 9 || cyc == 14;
  wire bt = 1'b1;
  wire bf = 1'b0;
  // Attempts on ticks 6 and 7, failing together after the fail control goes off
  wire f = cyc == 6 || cyc == 7;
  wire g = cyc == 8;

  typedef int ticks_t[$];
  ticks_t ticks[19];
  assert property (@(posedge clk) a |-> ##2 bf)
  else ticks[0].push_back($sampled(cyc));
  assert property (@(posedge clk) a |=> ##1 bf)
  else ticks[1].push_back($sampled(cyc));
  assert property (@(posedge clk) e ##[1:2] d |=> bf)
  else ticks[2].push_back($sampled(cyc));
  assert property (@(posedge clk) e ##[1:2] d |-> ##1 bf)
  else ticks[3].push_back($sampled(cyc));
  assert property (@(posedge clk) a |-> ##[1:3] bf)
  else ticks[4].push_back($sampled(cyc));
  assert property (@(posedge clk) a |-> bt [-> 1] ##2 bf)
  else ticks[5].push_back($sampled(cyc));
  assert property (@(posedge clk) a |-> bt [* 2] ##1 bf)
  else ticks[6].push_back($sampled(cyc));
  assert property (@(posedge clk) a |-> ##2 bt) ticks[7].push_back($sampled(cyc));
  assert property (@(posedge clk) e ##[1:2] d |=> bt) ticks[8].push_back($sampled(cyc));
  assert property (@(posedge clk) a |-> ##[1:3] bt) ticks[9].push_back($sampled(cyc));
  assert property (@(posedge clk) a |-> bt [* 1:$] ##1 bt) ticks[10].push_back($sampled(cyc));
  assert property (@(posedge clk) a |-> bt [-> 1] ##2 bt) ticks[11].push_back($sampled(cyc));
  // An attempt on each tick, failing on its own tick but for A, and B, which fail two later
  assert property (@(posedge clk) a ##2 bf)
  else ticks[12].push_back($sampled(cyc));
  cover property (@(posedge clk) a ##[1:3] bt) ticks[13].push_back($sampled(cyc));
  // An antecedent of no match per attempt. Its lowering tells no vacuous success apart, running
  // the pass action of each also under $assertvacuousoff, and also on the start tick of an
  // attempt of a match (not checked): only that A runs its action and the attempts starting
  // under the pass control off do not is checked
  assert property (@(posedge clk) (a ##1 bt) intersect (a ##1 bt) |-> ##1 bt)
    ticks[16].push_back($sampled(cyc));
  assert property (@(posedge clk) f ##[1:2] g |-> ##1 bf)
  else ticks[17].push_back($sampled(cyc));
  assert property (@(posedge clk) f |-> g [-> 1] ##1 bf)
  else ticks[18].push_back($sampled(cyc));
  // Procedural
  always @(posedge clk) begin
    assert property (a |-> ##2 bt) ticks[14].push_back($sampled(cyc));
    assert property (a |-> ##2 bf)
    else ticks[15].push_back($sampled(cyc));
  end

  task automatic check(int k, ticks_t exp);
    if (ticks[k] != exp) begin
      $write("%%Error: row %0d: got=%p exp=%p\n", k, ticks[k], exp);
      `stop;
    end
  endtask

  // Vacuous passes only where shown
  initial $assertvacuousoff;
  always @(negedge clk) begin
    if (cyc == 8) begin
      $assertpassoff;
      $assertfailoff;
    end
    if (cyc == 13) begin
      $assertnonvacuouson;
      $assertfailon;
    end
  end

  always @(posedge clk) begin
    if (cyc == 40) begin
      check(0, '{9});
      check(1, '{9});
      check(2, '{10});
      check(3, '{10});
      check(4, '{10});
      check(5, '{9});
      check(6, '{9});
      check(7, '{9});
      check(8, '{10});
      check(9, '{8});
      check(10, '{8});
      check(11, '{9});
      check(12, '{0, 1, 2, 3, 4, 5, 6, 9, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25,
                 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39});
      check(13, '{8});
      check(14, '{9});
      check(15, '{9});
      check(17, '{9, 9});
      check(18, '{9, 9});
      if (ticks[16].find_index(x) with (x == 9).size() != 1
          || ticks[16].find_index(x) with (x >= 8 && x <= 12 && x != 9).size() != 0) begin
        $write("%%Error: row 16: got=%p\n", ticks[16]);
        `stop;
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
