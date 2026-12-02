// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The failures of a reject_on that clears a wait of no bound, as `c ##[2:$] d`, are those of
// its attempts, also after the clear, and an attempt it rejects on its start fails once (IEEE
// 1800-2023 16.12.14, 16.14.1). The counts are those of a per-attempt reference.

module t (
    input clk
);
  localparam int TICKS = 45;
  localparam int TICKS2 = 20;
  // a, c, d and r of each tick
  localparam bit [3:0] STIM[TICKS] = '{
      4'b1110, 4'b0000, 4'b0010, 4'b1010, 4'b0000, 4'b0000, 4'b0100, 4'b1100, 4'b0001,
      4'b0000, 4'b1100, 4'b0010, 4'b0110, 4'b1010, 4'b0000, 4'b0000, 4'b1000, 4'b1010,
      4'b0100, 4'b1000, 4'b1110, 4'b1100, 4'b0000, 4'b0100, 4'b1100, 4'b0100, 4'b0010,
      4'b1100, 4'b1000, 4'b0100, 4'b0100, 4'b1000, 4'b0110, 4'b0000, 4'b0100, 4'b0100,
      4'b0111, 4'b1000, 4'b0001, 4'b0110, 4'b1100, 4'b1001, 4'b1100, 4'b0100, 4'b0000};
  // a2, c2, d2 and r2 of each tick
  localparam bit [3:0] STIM2[TICKS2] = '{
      4'b1001, 4'b0000, 4'b1000, 4'b0100, 4'b0001, 4'b0000, 4'b1000, 4'b0110, 4'b0000, 4'b1001,
      4'b0100, 4'b0010, 4'b1000, 4'b0001, 4'b0000, 4'b0100, 4'b0010, 4'b0000, 4'b1001, 4'b0000};
  int cyc = 0;
  bit a, c, d, r;
  bit a2, c2, d2, r2;
  initial {a, c, d, r} = STIM[0];
  initial {a2, c2, d2, r2} = STIM2[0];
  always @(negedge clk) begin
    ++cyc;
    if (cyc < TICKS) {a, c, d, r} = STIM[cyc];
    if (cyc < TICKS2) {a2, c2, d2, r2} = STIM2[cyc];
  end

  longint fails = 0;
  assert property (@(posedge clk) a |-> reject_on (r) (c |=> (d |=> c ##[2:$] d)))
  else ++fails;
  longint fails2[2];
  assert property (@(posedge clk) reject_on (r2) (a2 |=> c2 ##[1:$] d2))
  else ++fails2[0];
  assert property (@(posedge clk) reject_on (r2) (a2 |=> c2 ##[2:$] d2))
  else ++fails2[1];

  function automatic bit at(int t, int k);
    return STIM[t][k];
  endfunction

  // Whether the attempt started on tick s fails by the last tick
  function automatic bit fails_attempt(int s);
    int last;
    bit failed = 0;
    if (!at(s, 3)) return 0;
    if (!at(s, 2)) begin
      last = s;
    end else if (s + 1 >= TICKS) begin
      last = TICKS - 1;
    end else if (!at(s + 1, 1)) begin
      last = s + 1;
    end else if (s + 2 >= TICKS) begin
      last = TICKS - 1;
    end else if (!at(s + 2, 2)) begin
      last = s + 2;
      failed = 1;
    end else begin
      last = TICKS - 1;
      for (int u = s + 4; u < TICKS; ++u) begin
        if (at(u, 1)) begin
          last = u;
          break;
        end
      end
    end
    for (int t = s; t <= last; ++t) begin
      if (at(t, 0)) return 1;
    end
    return failed;
  endfunction

  // Whether the attempt of reject_on (r2) (a2 |=> c2 ##[m:$] d2) started on tick s fails by
  // tick n
  function automatic bit fails_attempt2(int s, int m, int n);
    if (STIM2[s][0]) return 1;
    if (!STIM2[s][3] || s + 1 >= n) return 0;
    if (STIM2[s + 1][0] || !STIM2[s + 1][2]) return 1;
    for (int u = s + 2; u < n; ++u) begin
      if (STIM2[u][0]) return 1;
      if (u >= s + 1 + m && STIM2[u][1]) return 0;
    end
    return 0;
  endfunction

  always @(negedge clk) begin
    if (cyc == TICKS2) begin
      for (int m = 1; m <= 2; ++m) begin
        automatic longint expFails = 0;
        for (int s = 0; s < TICKS2; ++s) expFails += fails_attempt2(s, m, TICKS2);
        `checkd(fails2[m - 1], expFails);
      end
    end
    if (cyc == TICKS) begin
      automatic longint expFails = 0;
      for (int s = 0; s < TICKS; ++s) expFails += fails_attempt(s);
      `checkd(fails, expFails);
      `checkd(fails, 3);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
