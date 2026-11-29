// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Ranges with bounds calculated at run time, and values of a queue left out, without the solver
module t_range_queue;
  int v, n, ok;
  int q[$], keep[$];
  int count[int];

  // Every value of count[] is within 200 of exp, and there are nvals of them
  task automatic check_counts(int nvals, int exp);
    `checkd(count.size(), nvals);
    foreach (count[i]) if (count[i] < exp - 200 || count[i] > exp + 200) `checkd(count[i], exp);
    count.delete();
  endtask

  initial begin
    // Bound with a shift of a variable read at run time
    n = 2;
    repeat (27000) begin
      ok = std::randomize(v) with {v > (3 << n); v < 40;};
      `checkd(ok, 1);
      if (v <= 12 || v >= 40) `stop;
      count[v]++;
    end
    check_counts(27, 1000);
    n = 3;
    repeat (15000) begin
      ok = std::randomize(v) with {v > (3 << n); v < 40;};
      `checkd(ok, 1);
      if (v <= 24 || v >= 40) `stop;
      count[v]++;
    end
    check_counts(15, 1000);
    // Empty range: fails, the value stays
    n = 4;
    v = 7;
    ok = std::randomize(v) with {v > (3 << n); v < 40;};
    `checkd(ok, 0);
    `checkd(v, 7);

    // Values of a queue left out of [10:25]: an empty queue
    q = {};
    repeat (16000) begin
      ok = std::randomize(v) with {v inside {[10:25]}; !(v inside {q});};
      `checkd(ok, 1);
      count[v]++;
    end
    foreach (count[i]) if (i < 10 || i > 25) `stop;
    check_counts(16, 1000);
    `checkd(q.size(), 0);

    // A queue with repeated values
    q = '{12, 12, 15, 20, 15};
    keep = q;
    repeat (13000) begin
      ok = std::randomize(v) with {v inside {[10:25]}; !(v inside {q});};
      `checkd(ok, 1);
      count[v]++;
    end
    foreach (count[i]) if (i < 10 || i > 25 || i inside {12, 15, 20}) `stop;
    check_counts(13, 1000);
    if (q != keep) `stop;

    // A queue that leaves nothing: fails, the value stays
    q = {};
    for (int i = 10; i <= 25; ++i) q.push_back(i);
    keep = q;
    v = 7;
    ok = std::randomize(v) with {v inside {[10:25]}; !(v inside {q});};
    `checkd(ok, 0);
    `checkd(v, 7);
    if (q != keep) `stop;

    // A dist of four single values, two of them in the queue; the others keep weights 2 : 4
    q = '{12, 15};
    keep = q;
    repeat (3000) begin
      ok = std::randomize(v) with {v dist {12 := 1, 13 := 2, 15 := 3, 18 := 4}; !(v inside {q});};
      `checkd(ok, 1);
      count[v]++;
    end
    `checkd(count.size(), 2);
    if (count[13] < 800 || count[13] > 1200) `checkd(count[13], 1000);
    if (count[18] < 1800 || count[18] > 2200) `checkd(count[18], 2000);
    count.delete();
    if (q != keep) `stop;

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
