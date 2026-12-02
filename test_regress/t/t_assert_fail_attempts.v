// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each failing attempt runs the fail action, and each passing attempt of a negation the pass
// action, also several on one tick, and one failing several checks on a tick runs it once
// (IEEE 1800-2023 16.14.1). The counts are those of a per-attempt reference.

module t (
    input clk
);
  localparam int TICKS = 150;
  localparam int N = 9;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire d = crc[21] | crc[25];
  wire e = crc[29] | crc[33];
  wire r = crc[41] & crc[47];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  int passes[N];
  int fails[N];
  assert property (@(posedge clk) a ##1 b) ++passes[0];
  else ++fails[0];
  // A reject on the tick a step fails fails the attempt once
  assert property (@(posedge clk) reject_on (r) (a ##1 b)) ++passes[1];
  else ++fails[1];
  // The rejected attempts of the operand of a negation pass it (16.12.3)
  assert property (@(posedge clk) not (e ##1 d ##1 a)) ++passes[2];
  else ++fails[2];
  assert property (@(posedge clk) not (a ##1 b)) ++passes[3];
  else ++fails[3];
  // Each attempt of an implication failing on a tick runs the fail action
  assert property (@(posedge clk) e |-> (d ##1 a)) ++passes[4];
  else ++fails[4];
  // A reject ends each attempt in flight once, also one failing on its tick
  assert property (@(posedge clk) sync_reject_on (r) (d |-> a)) ++passes[5];
  else ++fails[5];
  assert property (@(posedge clk) reject_on (r) (e |-> (a ##1 b))) ++passes[6];
  else ++fails[6];
  // A reject ends an attempt once, as its first step after the start is on the same tick
  assert property (@(posedge clk) reject_on (r) (a |=> d)) ++passes[7];
  else ++fails[7];
  assert property (@(posedge clk) reject_on (r) (e |=> a ##1 b)) ++passes[8];
  else ++fails[8];
  // A reject in the consequent over an implication fails each attempt once
  int consFails = 0;
  assert property (@(posedge clk) e |=> reject_on (r) (d |-> a))
  else ++consFails;

  // Sampled values of each tick
  bit ah[TICKS + 2], bh[TICKS + 2], dh[TICKS + 2], eh[TICKS + 2], rh[TICKS + 2];
  int ticks = 0;
  always @(posedge clk) begin
    if (ticks <= TICKS) begin
      ah[ticks] = a;
      bh[ticks] = b;
      dh[ticks] = d;
      eh[ticks] = e;
      rh[ticks] = r;
    end
    ++ticks;
  end

  // Outcome of the attempt of property p started on tick s: 1 passing, 0 failing, -1 not
  // decided before tick n; t is the tick it is decided on
  function automatic int outcome(int p, int s, int n, output int t);
    t = s;
    case (p)
      0: begin
        if (!ah[s]) return 0;
        t = s + 1;
        if (t >= n) return -1;
        return int'(bh[t]);
      end
      1: begin
        if (rh[s] || !ah[s]) return 0;
        t = s + 1;
        if (t >= n) return -1;
        return int'(!rh[t] && bh[t]);
      end
      2: begin
        if (!eh[s]) return 1;
        t = s + 1;
        if (t >= n) return -1;
        if (!dh[t]) return 1;
        t = s + 2;
        if (t >= n) return -1;
        return int'(!ah[t]);
      end
      3: begin
        if (!ah[s]) return 1;
        t = s + 1;
        if (t >= n) return -1;
        return int'(!bh[t]);
      end
      4: begin
        if (!eh[s]) return 1;
        if (!dh[s]) return 0;
        t = s + 1;
        if (t >= n) return -1;
        return int'(ah[t]);
      end
      5: return int'(!rh[s] && (!dh[s] || ah[s]));
      6: begin
        if (rh[s]) return 0;
        if (!eh[s]) return 1;
        if (!ah[s]) return 0;
        t = s + 1;
        if (t >= n) return -1;
        return int'(!rh[t] && bh[t]);
      end
      7: begin
        if (rh[s]) return 0;
        if (!ah[s]) return 1;
        t = s + 1;
        if (t >= n) return -1;
        return int'(!rh[t] && dh[t]);
      end
      8: begin
        if (rh[s]) return 0;
        if (!eh[s]) return 1;
        t = s + 1;
        if (t >= n) return -1;
        if (rh[t] || !ah[t]) return 0;
        t = s + 2;
        if (t >= n) return -1;
        return int'(!rh[t] && bh[t]);
      end
      default: begin
        `stop;
        return -1;
      end
    endcase
  endfunction

  // Attempts of property p decided before tick n with the outcome
  function automatic int expCount(int p, int n, int outc);
    int count = 0;
    int t;
    for (int s = 0; s < n; ++s) if (outcome(p, s, n, t) == outc && t < n) ++count;
    return count;
  endfunction

  always @(negedge clk) begin
    if (ticks == TICKS) begin
      automatic int expConsFails = 0;
      for (int p = 0; p < N; ++p) begin
        `checkd(passes[p], expCount(p, TICKS, 1));
        `checkd(fails[p], expCount(p, TICKS, 0));
      end
      for (int s = 0; s + 1 < TICKS; ++s) begin
        if (eh[s] && (rh[s + 1] || (dh[s + 1] && !ah[s + 1]))) ++expConsFails;
      end
      `checkd(consFails, expConsFails);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
