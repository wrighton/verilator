// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An attempt in flight keeps the action controls of its start tick (IEEE 1800-2023 20.11): one
// started before a PassOff, FailOff or VacuousOff runs its action after it, and one started under
// it does not after the control is on again. The counts are those of a per-attempt reference.

module t (
    input clk
);
  // Windows of 30 ticks, each of a control, pass, fail and vacuous, going off after its tick 3
  // and on again after its tick 20. The attempt of interest starts before the off on tick 2
  // and completes after it, in the first three windows, or starts under it on tick 18 and
  // completes after the on, in the last three.
  localparam int WINDOW = 30;
  localparam int TICKS = 6 * WINDOW;
  localparam int N = 8;
  int cyc = 0;
  wire [31:0] window = cyc / WINDOW;
  wire [31:0] wtick = cyc % WINDOW;
  wire [1:0] kind = 2'(window % 3);  // 0 pass, 1 fail, 2 vacuous
  wire e = wtick == (window < 3 ? 2 : 18);
  // Passing in a pass window, failing in a fail one, passing vacuously in a vacuous one
  wire a = kind != 1;
  wire d = kind != 2;
  wire r = kind == 2 && (wtick == 4 || wtick == 21);

  always @(posedge clk) cyc <= cyc + 1;

  // Of each window, as the actions run in the window of their attempt
  int passes[N][6];
  int fails[N][6];
  assert property (@(posedge clk) e |-> ##3 a) ++passes[0][$sampled(window)];
  else ++fails[0][$sampled(window)];
  assert property (@(posedge clk) e ##[1:2] d |-> ##1 a) ++passes[1][$sampled(window)];
  else ++fails[1][$sampled(window)];
  assert property (@(posedge clk) accept_on (r) (e |-> ##3 a)) ++passes[2][$sampled(window)];
  else ++fails[2][$sampled(window)];
  assert property (@(posedge clk) accept_on (r) (e ##[1:2] d |-> ##1 a)) ++passes[3][$sampled(window)];
  else ++fails[3][$sampled(window)];
  assert property (@(posedge clk) e ##2 d |-> a) ++passes[4][$sampled(window)];
  else ++fails[4][$sampled(window)];
  c_seq: cover property (@(posedge clk) e ##3 a) ++passes[5][$sampled(window)];
  cover property (@(posedge clk) e ##[1:2] d ##1 a) ++passes[6][$sampled(window)];
  cover property (@(posedge clk) accept_on (r) (e |-> ##3 a)) ++passes[7][$sampled(window)];

  // The controls, and their state on each tick
  bit passOn = 1, failOn = 1, vacuousOn = 1;
  always @(negedge clk) begin
    if (wtick == 4) begin
      case (kind)
        0: begin
          $assertpassoff;
          passOn = 0;
        end
        1: begin
          $assertfailoff;
          failOn = 0;
        end
        default: begin
          $assertvacuousoff;
          vacuousOn = 0;
        end
      endcase
    end
    if (wtick == 21) begin
      case (kind)
        1: begin
          $assertfailon;
          failOn = 1;
        end
        default: begin
          $assertpasson;
          passOn = 1;
          vacuousOn = 1;
        end
      endcase
    end
  end

  // Sampled values and controls of each tick
  bit ah[TICKS + 4], dh[TICKS + 4], eh[TICKS + 4], rh[TICKS + 4];
  bit passOnh[TICKS + 4], failOnh[TICKS + 4], vacuousOnh[TICKS + 4];
  int ticks = 0;
  always @(posedge clk) begin
    if (ticks <= TICKS) begin
      ah[ticks] = a;
      dh[ticks] = d;
      eh[ticks] = e;
      rh[ticks] = r;
      passOnh[ticks] = passOn;
      failOnh[ticks] = failOn;
      vacuousOnh[ticks] = vacuousOn;
    end
    ++ticks;
  end

  // Outcome of the attempt of property p started on tick s: 1 passing, 2 passing vacuously, 0
  // failing, 3 no outcome of a cover, -1 not decided before tick n; t is the tick it is decided
  // on
  function automatic int outcome(int p, int s, int n, output int t);
    bit pending[TICKS + 8];
    bit matched = 0;
    case (p)
      0, 2, 7: begin
        for (t = s; t <= s + 3; ++t) begin
          if (t >= n) return -1;
          if (p != 0 && rh[t]) return 2;
          if (t == s && !eh[t]) return 2;
        end
        t = s + 3;
        // A cover property runs its pass statement on a vacuous success too (16.14.3)
        return p == 7 && !ah[t] ? 3 : int'(ah[t]);
      end
      1, 3: begin
        for (t = s; t <= s + 3; ++t) begin
          if (t >= n) return -1;
          if (p == 3 && rh[t]) return 2;
          if (t == s && !eh[t]) return 2;
          if (t >= s + 1 && t <= s + 2 && dh[t]) begin
            pending[t+1] = 1;
            matched = 1;
          end
          if (pending[t] && !ah[t]) return 0;
          if (t >= s + 2 && !pending[t+1]) return matched ? 1 : 2;
        end
        return matched ? 1 : 2;
      end
      4: begin
        t = s;
        if (!eh[s]) return 2;
        t = s + 2;
        if (t >= n) return -1;
        if (!dh[t]) return 2;
        return int'(ah[t]);
      end
      5: begin
        t = s + 3;
        if (t >= n) return -1;
        return eh[s] && ah[t] ? 1 : 3;
      end
      6: begin
        // A cover property succeeds once, on the first match of its attempt
        for (t = s + 2; t <= s + 3; ++t) begin
          if (t >= n) return -1;
          if (eh[s] && dh[t-1] && ah[t]) return 1;
        end
        return 3;
      end
      default: begin
        `stop;
        return -1;
      end
    endcase
  endfunction

  // Actions of property p run for the attempts decided in window w with the outcome, passing
  // vacuously too, as the controls on their start tick enable them
  function automatic int expCount(int p, int w, int outc);
    int count = 0;
    int t;
    for (int s = 0; s < TICKS; ++s) begin
      const int o = outcome(p, s, TICKS, t);
      if (!(o == outc || (outc == 1 && o == 2)) || t >= TICKS || t / WINDOW != w) continue;
      if (o == 0 ? !failOnh[s] : !passOnh[s] || (o == 2 && !vacuousOnh[s])) continue;
      ++count;
    end
    return count;
  endfunction

  // The attempts of property p matching before the end
  function automatic int coverMatches(int p);
    int count = 0;
    int t;
    for (int s = 0; s < TICKS; ++s) count += int'(outcome(p, s, TICKS, t) == 1);
    return count;
  endfunction

  always @(negedge clk) begin
    if (ticks == TICKS) begin
      for (int p = 0; p < N; ++p) begin
        for (int w = 0; w < 6; ++w) begin
          `checkd(passes[p][w], expCount(p, w, 1));
          `checkd(fails[p][w], expCount(p, w, 0));
        end
      end
      // Its coverage counts every attempt matching, whatever the action controls
      $display("COVEXP c_seq %0d", coverMatches(5));
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
