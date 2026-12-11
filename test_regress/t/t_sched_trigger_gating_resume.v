// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Gated triggers fire as often as what they read changes, with nothing else written to compute
// them anyway: what logic writes once it resumes after a delay, the time, and what a dynamic wait
// writes evaluating its condition while the triggers are computed

module t;
  // Logic resuming after a delay, reading what it writes
  bit tick;
  int n_tick = 0;
  assign #3 tick = ~tick;
  always @(tick) n_tick++;

  // The time, which no write changes
  bit armed = 0;
  int n_time = 0;
  int n_realtime = 0;
  always @(posedge (armed & 1'($time)))++n_time;
  always @(negedge (armed & 1'(int'($realtime))))++n_realtime;

  // A dynamic wait writing in its condition, read by a trigger, and by many triggers
  int src = 0;
  int value = 0;
  int n_value = 0;
  int n_shared[260];
  bit go = 0;
  bit done = 0;
  always @(value + 7)++n_value;
  for (genvar i = 0; i < 260; ++i) begin : gen_shared
    always @(value + (i + 8))++n_shared[i];
  end
  initial begin
    // verilator lint_off SIDEEFFECT
    wait (($sscanf($sformatf("%0d", src), "%d", value) == 1) && go);
    // verilator lint_on SIDEEFFECT
    done = 1;
  end

  // A dynamic wait whose condition calls a function writing in a loop, read by a trigger
  int looped = 0;
  int n_looped = 0;
  bit looped_done = 0;
  always @(looped + 3)++n_looped;
  function automatic bit loop_write(int n);
    for (int i = 0; i < n; ++i) looped = i;
    return n == 0;
  endfunction
  initial begin
    // verilator lint_off SIDEEFFECT
    wait (!loop_write(src));
    // verilator lint_on SIDEEFFECT
    looped_done = 1;
  end

  // A loop condition writing what a trigger reads, in a process waiting within the loop
  int counted = 0;
  int n_counted = 0;
  always @(counted + 5)++n_counted;
  initial begin
    while (++counted < 3) #1;
  end

  // Edges of expressions of a variable many triggers read
  logic [8:0] pick = 0;
  int n_pick[300];
  for (genvar i = 0; i < 300; ++i) begin : gen_pick
    always @(posedge (pick == 9'(i)))++n_pick[i];
  end
  initial begin
    for (int k = 1; k <= 5; ++k) #1 pick = 9'(k * 50);
    #1;
    foreach (n_pick[i]) `checkd(n_pick[i], (i % 50 == 0 && i != 0 && i <= 250) ? 1 : 0);
    `checkd(counted, 3);
    `checkd(n_counted, 3);
  end

  initial begin
    #1 src = 11;
    #2;
    `checkd(value, 11);
    `checkd(n_value, 1);
    foreach (n_shared[i]) `checkd(n_shared[i], 1);
    `checkd(done, 0);
    `checkd(looped, 10);
    `checkd(n_looped, 1);
    `checkd(looped_done, 1);
    go = 1;
    #1;
    `checkd(done, 1);
    armed = 1;
    repeat (8) #1;
    #35;
    `checkd(n_time, 10);
    `checkd(n_realtime, 9);
    `checkd(n_tick, 15);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
