// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Statically scheduled waits on an event started before a trigger wake on it, also when a wait
// on the event with a condition starts after the trigger in its time step, and a wait with a
// condition false at the trigger does not wake on it (IEEE 1800-2023 15.5.2, 9.4.2)

module t;
  localparam int N = `N;
  localparam int F = 3;

  // Many processes waiting on events, with and without a condition, among them a statically
  // scheduled process, each wake once per trigger
  event e;
  event e2;
  bit en[N];
  bit late_en;
  int plain_wakes[N];
  int qual_wakes[N];
  int always_wakes = 0;
  for (genvar k = 0; k < N; ++k) begin : g_wait
    initial
      forever begin
        @e2;
        plain_wakes[k] += 1;
      end
    initial
      forever begin
        @(e iff en[k]);
        qual_wakes[k] += 1;
      end
  end
  always @(e2) always_wakes += 1;

  // Likewise for a statically scheduled process alone waiting on an event without a condition
  event e4;
  int e4_wakes = 0;
  always @(e4) e4_wakes += 1;

  // A wait with a condition false at the trigger does not wake on it when the condition becomes
  // true before another wait on the event starts in its time step
  event e3;
  bit en3;
  int old_seen = 0;
  initial begin
    @(e3 iff en3);
    old_seen = int'($time);
  end

  initial begin
    late_en = 1'b0;
    en3 = 1'b0;
    foreach (en[k]) en[k] = k % 2 == 1;
    for (int i = 0; i < F; ++i) begin
      #2;
      ->e;
      fork
        begin
          ->e2;
          @(e2 iff late_en);
        end
        begin
          ->e4;
          @(e4 iff late_en);
        end
      join_none
    end
    #1;
    foreach (plain_wakes[k]) begin
      `checkd(plain_wakes[k], F);
      `checkd(qual_wakes[k], en[k] ? F : 0);
    end
    `checkd(always_wakes, F);
    `checkd(e4_wakes, F);
    #2;
    ->e3;
    en3 = 1'b1;
    fork
      @e3;
    join_none
    #1;
    `checkd(old_seen, 0);
    ->e3;
    #1;
    `checkd(old_seen, 10);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
