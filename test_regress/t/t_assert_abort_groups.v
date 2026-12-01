// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An abort over an implication of an antecedent of several matches ends each attempt in
// flight, accepting or rejecting it, and each attempt otherwise passes, vacuously too, or
// fails once (IEEE 1800-2023 16.12.7, 16.12.14, 16.14.1), running the action if on when it
// started (20.11). An accepted attempt succeeds vacuously (16.14.8). Of nested aborts, the
// outermost holding decides. Of their negation, an accepted attempt fails and a rejected one
// passes vacuously (16.12.3). The counts are those of a per-attempt reference.

module t (
    input clk
);
  localparam int TICKS = 220;
  localparam int N = 13;
  localparam int PASS_OFF = 40;
  localparam int PASS_ON = 80;
  localparam int FAIL_OFF = 90;
  localparam int FAIL_ON = 130;
  localparam int VACUOUS_OFF = 150;
  localparam int VACUOUS_ON = 190;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  wire a = crc[0] | crc[3];
  wire d = crc[21] | crc[25];
  wire e = crc[29] | crc[33];
  wire r = crc[41] & crc[47];
  wire q = crc[51] & crc[57];
  // Of nested aborts over another stimulus
  wire pa = crc[0] | crc[1];
  wire pb = crc[4] ^ crc[6];
  wire pe = crc[16] & crc[19] & crc[20];
  wire pr = crc[22] & crc[23];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  int passes[N];
  int fails[N];
  assert property (@(posedge clk) accept_on (r) (e ##[1:2] d |-> a)) ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) sync_reject_on (r) (e ##[1:2] d |=> a)) ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) reject_on (r) (e ##[1:2] d |-> a))
  else ++fails[2];
  always @(negedge clk) begin
    if (cyc == FAIL_OFF) $assertcontrol(9, 1, 4);  // FailOff of concurrent assumptions
    if (cyc == FAIL_ON) $assertcontrol(8, 1, 4);  // FailOn
    if (cyc == PASS_OFF) $assertcontrol(7, 1, 4);  // PassOff
    if (cyc == PASS_ON) $assertcontrol(6, 1, 4);  // PassOn
    if (cyc == VACUOUS_OFF) $assertcontrol(11, 1, 4);  // VacuousOff
    if (cyc == VACUOUS_ON) $assertcontrol(6, 1, 4);  // PassOn
  end
  assume property (@(posedge clk) accept_on (r) (e ##[1:2] d |-> a)) ++passes[3];
  else ++fails[3];
  assume property (@(posedge clk) sync_reject_on (r) (e ##[1:2] d |=> a)) ++passes[4];
  else ++fails[4];
  assert property (@(posedge clk) reject_on (r) (accept_on (q) (e ##1 d |=> a))) ++passes[5];
  else ++fails[5];
  assert property (@(posedge clk) accept_on (r) (sync_reject_on (q) (d |-> a))) ++passes[6];
  else ++fails[6];
  assume property (@(posedge clk) reject_on (r) (accept_on (q) (e ##[1:2] d |-> a)))
    ++passes[7];
  else ++fails[7];
  assert property (@(posedge clk) accept_on (pr) reject_on (pe) (pa |=> pb)) ++passes[8];
  else ++fails[8];
  assert property (@(posedge clk) reject_on (pe) accept_on (pr) (pa ##1 pb)) ++passes[9];
  else ++fails[9];
  assert property (@(posedge clk) not reject_on (pr) (pa |=> pb)) ++passes[10];
  else ++fails[10];
  assert property (@(posedge clk) not accept_on (pr) (pa |=> pb)) ++passes[11];
  else ++fails[11];
  assume property (@(posedge clk) not reject_on (pr) (pa |=> pb)) ++passes[12];
  else ++fails[12];

  // Sampled values of each tick
  bit ah[TICKS + 4], dh[TICKS + 4], eh[TICKS + 4], rh[TICKS + 4], qh[TICKS + 4];
  bit pah[TICKS + 4], pbh[TICKS + 4], peh[TICKS + 4], prh[TICKS + 4];
  int ticks = 0;
  always @(posedge clk) begin
    if (ticks <= TICKS) begin
      ah[ticks] = a;
      dh[ticks] = d;
      eh[ticks] = e;
      rh[ticks] = r;
      qh[ticks] = q;
      pah[ticks] = pa;
      pbh[ticks] = pb;
      peh[ticks] = pe;
      prh[ticks] = pr;
    end
    ++ticks;
  end

  // Outcome of the attempt of property p started on tick s: 1 passing, 2 passing vacuously,
  // 0 failing, -1 not decided before tick n; t is the tick it is decided on
  function automatic int outcome(int p, int s, int n, output int t);
    // The consequent of a match of the antecedent on tick m is checked on tick m + delay
    const int delay = p == 1 || p == 4 ? 1 : 0;
    bit pending[TICKS + 4];
    bit matched = 0;
    if (p == 5) begin
      for (t = s; t <= s + 2; ++t) begin
        if (t >= n) return -1;
        if (rh[t]) return 0;
        if (qh[t]) return 2;
        if (t == s && !eh[t]) return 2;
        if (t == s + 1 && !dh[t]) return 2;
      end
      t = s + 2;
      return int'(ah[t]);
    end
    if (p == 8 || p == 9) begin
      for (t = s; t <= s + 1; ++t) begin
        if (t >= n) return -1;
        // The outer abort decides first
        if (p == 8 && prh[t]) return 2;
        if (peh[t]) return 0;
        if (p == 9 && prh[t]) return 2;
        if (t == s && !pah[t]) return p == 8 ? 2 : 0;
      end
      t = s + 1;
      return int'(pbh[t]);
    end
    if (p >= 10) begin
      // Of the negation: the inner accepted or passing fails it, rejected or failing passes it
      for (t = s; t <= s + 1; ++t) begin
        if (t >= n) return -1;
        if (prh[t]) return p == 11 ? 0 : 2;
        if (t == s && !pah[t]) return 0;
      end
      t = s + 1;
      return pbh[t] ? 0 : 1;
    end
    if (p == 6) begin
      t = s;
      if (rh[t]) return 2;
      if (qh[t]) return 0;
      if (!dh[t]) return 2;
      return int'(ah[t]);
    end
    for (t = s; t <= s + 2 + delay; ++t) begin
      if (t >= n) return -1;
      if (p == 7 && rh[t]) return 0;
      if (p == 7 && qh[t]) return 2;
      if (rh[t]) return p == 0 || p == 3 ? 2 : 0;
      if (t == s && !eh[t]) return 2;
      if (t >= s + 1 && t <= s + 2 && dh[t]) begin
        pending[t + delay] = 1;
        matched = 1;
      end
      if (pending[t] && !ah[t]) return 0;
      // Passing once the antecedent cannot match again and no consequent is pending
      if (t >= s + 2 && !pending[t + 1]) return matched ? 1 : 2;
    end
    return matched ? 1 : 2;
  endfunction

  // True if the action of property p of the outcome is on for the attempt started on tick s
  function automatic bit actionOn(int p, int s, int outc);
    if (p != 3 && p != 4 && p != 7 && p != 12) return 1;
    if (outc == 2 && s >= VACUOUS_OFF && s < VACUOUS_ON) return 0;
    if (outc != 0) return s < PASS_OFF || s >= PASS_ON;
    return s < FAIL_OFF || s >= FAIL_ON;
  endfunction

  // Actions of property p run for the attempts decided before tick n with the outcome
  function automatic int expCount(int p, int n, int outc);
    int count = 0;
    int t;
    for (int s = 0; s < n; ++s) begin
      const int o = outcome(p, s, n, t);
      if ((o == outc || (outc == 1 && o == 2)) && t < n && actionOn(p, s, o)) ++count;
    end
    return count;
  endfunction

  always @(negedge clk) begin
    if (ticks == TICKS) begin
      for (int p = 0; p < N; ++p) begin
        if (p != 2) `checkd(passes[p], expCount(p, TICKS, 1));
        `checkd(fails[p], expCount(p, TICKS, 0));
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
