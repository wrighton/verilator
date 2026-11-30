// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each attempt of an assertion or an assumption succeeding vacuously runs the pass action
// (IEEE 1800-2023 16.12.7, 16.14.1), also on a tick another attempt fails, and under an abort
// that does not fire on its start tick (16.12.14). The counts are those of a per-attempt
// reference.

module t (
    input clk
);
  localparam int TICKS = 150;
  localparam int N = 15;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  // The windows of ticks with the fail action, and the pass action, of the assumptions off
  localparam int FAIL_OFF = 40;
  localparam int FAIL_ON = 80;
  localparam int PASS_OFF = 90;
  localparam int PASS_ON = 130;
  // An attempt ending on the first tick of a window passes where the fail action is off, and
  // fails where the pass action is off, so it runs its action as one started there would
  wire a = cyc == FAIL_OFF || cyc == FAIL_ON
      || (cyc != PASS_OFF && cyc != PASS_ON && (crc[0] | crc[3]));
  wire c = crc[13] & crc[17];
  wire d = crc[21] | crc[25];
  wire e = crc[29] | crc[33];
  // An accept_on condition holding only where no attempt of d |=> e is pending
  bit dPrev = 0;
  wire r = crc[41] & crc[47];
  wire rAcc = r & !dPrev;
  // Abort conditions holding only where no attempt of e ##1 d |=> a is pending
  bit ePrev = 0, ePrev2 = 0;
  wire q = crc[51] & crc[57];
  wire rNest = r & !ePrev & !ePrev2;
  wire cNest = q & !ePrev & !ePrev2;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    dPrev <= d;
    ePrev <= e;
    ePrev2 <= ePrev;
  end

  int passes[N];
  int fails[N];
  assert property (@(posedge clk) e |=> a) ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) e |-> (d ##1 a)) ++passes[1];
  else;
  assert property (@(posedge clk) e |-> (d ##[1:1] a)) ++passes[2];
  else;
  assert property (@(posedge clk) e |-> (s_eventually c)) ++passes[3];
  else;
  assert property (@(posedge clk) accept_on (rAcc) (d |=> e)) ++passes[4];
  else ++fails[4];
  assert property (@(posedge clk) sync_accept_on (r) (e |-> a)) ++passes[5];
  else ++fails[5];
  assert property (@(posedge clk) sync_reject_on (r) (d |-> a)) ++passes[6];
  else;
  assert property (@(posedge clk) reject_on (r) (e |=> a)) ++passes[7];
  else;
  // The fail controls apply to the fail action only, and the pass controls to the pass action
  // (20.11), also on a tick another attempt fails
  always @(negedge clk) begin
    if (cyc == FAIL_OFF) $assertcontrol(9, 1, 4);  // FailOff of concurrent assumptions
    if (cyc == FAIL_ON) $assertcontrol(8, 1, 4);  // FailOn
    if (cyc == PASS_OFF) $assertcontrol(7, 1, 4);  // PassOff
    if (cyc == PASS_ON) $assertcontrol(6, 1, 4);  // PassOn
  end
  assume property (@(posedge clk) e |=> a) ++passes[8];
  else ++fails[8];
  assume property (@(posedge clk) d ##1 a) ++passes[9];
  else;
  assume property (@(posedge clk) ##1 a) ++passes[10];
  else ++fails[10];
  // Of an antecedent of several ticks under an abort, attempts on one tick (16.12.14). Under
  // nested aborts, as here, only one attempt is in flight when an abort accepts, as attempts
  // accepted together there pass once (known limit).
  assert property (@(posedge clk) accept_on (rNest) (accept_on (cNest) (e ##1 d |=> a)))
    ++passes[13];
  else ++fails[13];
  // An antecedent of more than 16 ticks, none of whose attempts passes vacuously
  assert property (@(posedge clk) accept_on (r) (cyc >= 0 ##1 cyc >= 0 ##1 cyc >= 0 ##1 cyc >= 0
      ##1 cyc >= 0 ##1 cyc >= 0 ##1 cyc >= 0 ##1 cyc >= 0 ##1 cyc >= 0 ##1 cyc >= 0 ##1 cyc >= 0
      ##1 cyc >= 0 ##1 cyc >= 0 ##1 cyc >= 0 ##1 cyc >= 0 ##1 cyc >= 0 ##1 cyc >= 0 ##1 cyc >= 0
      |-> a))
    ++passes[14];
  else ++fails[14];
  assert property (@(posedge clk) accept_on (r) (e ##1 d |-> a)) ++passes[11];
  else ++fails[11];
  assert property (@(posedge clk) sync_reject_on (r) (e ##2 d |=> a)) ++passes[12];
  else ++fails[12];

  // Sampled values of each tick
  bit ah[TICKS + 1], ch[TICKS + 1], dh[TICKS + 1], eh[TICKS + 1], rh[TICKS + 1];
  bit rAcch[TICKS + 1], rNesth[TICKS + 1], cNesth[TICKS + 1];
  int ticks = 0;
  always @(posedge clk) begin
    if (ticks <= TICKS) begin
      ah[ticks] = a;
      ch[ticks] = c;
      dh[ticks] = d;
      eh[ticks] = e;
      rh[ticks] = r;
      rAcch[ticks] = rAcc;
      rNesth[ticks] = rNest;
      cNesth[ticks] = cNest;
    end
    ++ticks;
  end

  // Outcome of the attempt of property p started on tick s: 1 passing, 0 failing, -1 not
  // decided before tick n; t is the tick it is decided on
  function automatic int outcome(int p, int s, int n, output int t);
    t = s;
    case (p)
      0, 8: begin
        if (!eh[s]) return 1;
        t = s + 1;
        if (t >= n) return -1;
        return int'(ah[t]);
      end
      1, 2: begin
        if (!eh[s]) return 1;
        if (!dh[s]) return 0;
        t = s + 1;
        if (t >= n) return -1;
        return int'(ah[t]);
      end
      3: begin
        if (!eh[s]) return 1;
        for (t = s; t < n; ++t) if (ch[t]) return 1;
        return -1;
      end
      4: begin
        if (rAcch[s] || !dh[s]) return 1;
        t = s + 1;
        if (t >= n) return -1;
        return int'(rAcch[t] || eh[t]);
      end
      5: return int'(rh[s] || !eh[s] || ah[s]);
      6: return int'(!rh[s] && (!dh[s] || ah[s]));
      7: begin
        if (rh[s]) return 0;
        if (!eh[s]) return 1;
        t = s + 1;
        if (t >= n) return -1;
        return int'(!rh[t] && ah[t]);
      end
      9: begin
        if (!dh[s]) return 0;
        t = s + 1;
        if (t >= n) return -1;
        return int'(ah[t]);
      end
      11: begin
        if (rh[s]) return 1;
        if (!eh[s]) return 1;
        t = s + 1;
        if (t >= n) return -1;
        return int'(rh[t] || !dh[t] || ah[t]);
      end
      12: begin
        if (rh[s]) return 0;
        if (!eh[s]) return 1;
        for (t = s + 1; t <= s + 3; ++t) begin
          if (t >= n) return -1;
          if (rh[t]) return 0;
          if (t == s + 2 && !dh[t]) return 1;
        end
        t = s + 3;
        return int'(ah[t]);
      end
      13: begin
        for (t = s; t <= s + 2; ++t) begin
          if (t >= n) return -1;
          if (rNesth[t] || cNesth[t]) return 1;
          if (t == s && !eh[t]) return 1;
          if (t == s + 1 && !dh[t]) return 1;
        end
        t = s + 2;
        return int'(ah[t]);
      end
      14: begin
        for (t = s; t <= s + 17; ++t) begin
          if (t >= n) return -1;
          if (rh[t]) return 1;
        end
        t = s + 17;
        return int'(ah[t]);
      end
      10: begin
        t = s + 1;
        if (t >= n) return -1;
        return int'(ah[t]);
      end
      default: begin
        `stop;
        return -1;
      end
    endcase
  endfunction

  // True if the action of property p of the outcome is on at tick t
  function automatic bit actionOn(int p, int t, int outc);
    if (p < 8 || p > 10) return 1;
    if (outc == 1) return t < PASS_OFF || t >= PASS_ON;
    return t < FAIL_OFF || t >= FAIL_ON;
  endfunction

  // Actions of property p run for the attempts decided before tick n with the outcome
  function automatic int expCount(int p, int n, int outc);
    int count = 0;
    int t;
    for (int s = 0; s < n; ++s) begin
      if (outcome(p, s, n, t) == outc && t < n && actionOn(p, t, outc)) ++count;
    end
    return count;
  endfunction

  always @(negedge clk) begin
    if (ticks == TICKS) begin
      for (int p = 0; p < N; ++p) begin
        `checkd(passes[p], expCount(p, TICKS, 1));
        if (p == 0 || p == 4 || p == 5 || p == 8 || p >= 10) begin
          `checkd(fails[p], expCount(p, TICKS, 0));
        end
        else begin
          `checkd(fails[p], 0);
        end
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
