// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each passing attempt of an implication after an antecedent of more than one tick runs the
// pass action, also its vacuous successes, several on one tick and on a tick another attempt
// fails (IEEE 1800-2023 16.14.1). The counts are those of a per-attempt reference.

module t (
    input clk
);
  localparam int TICKS = 150;
  localparam int N = 3;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire d = crc[21] | crc[25];
  wire e = crc[29] | crc[33];

  always @(posedge clk) crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};

  int passes[N];
  int fails[N];
  int ticks = 0;
  assert property (@(posedge clk) e ##1 a |-> d ##1 b) ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) a ##2 b |=> d) ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) a ##1 b |-> ##1 (e throughout d ##1 a)) ++passes[2];
  else ++fails[2];

  // Sampled values of each tick
  bit ah[TICKS + 4], bh[TICKS + 4], dh[TICKS + 4], eh[TICKS + 4];
  always @(posedge clk) begin
    if (ticks <= TICKS) begin
      ah[ticks] = a;
      bh[ticks] = b;
      dh[ticks] = d;
      eh[ticks] = e;
    end
    ++ticks;
  end

  // Outcome of the attempt of property p started on tick s: 1 passing, 0 failing; t is the
  // tick it is decided on
  function automatic int outcome(int p, int s, output int t);
    case (p)
      0: begin
        t = s;
        if (!eh[s]) return 1;
        t = s + 1;
        if (!ah[t] || !dh[t]) return int'(!ah[t]);
        t = s + 2;
        return int'(bh[t]);
      end
      1: begin
        t = s;
        if (!ah[s]) return 1;
        t = s + 2;
        if (!bh[t]) return 1;
        t = s + 3;
        return int'(dh[t]);
      end
      2: begin
        t = s;
        if (!ah[s]) return 1;
        t = s + 1;
        if (!bh[t]) return 1;
        t = s + 2;
        if (!eh[t] || !dh[t]) return 0;
        t = s + 3;
        return int'(eh[t] && ah[t]);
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
    for (int s = 0; s < n; ++s) if (outcome(p, s, t) == outc && t < n) ++count;
    return count;
  endfunction

  always @(negedge clk) begin
    if (ticks == TICKS) begin
      for (int p = 0; p < N; ++p) begin
        `checkd(passes[p], expCount(p, TICKS, 1));
        `checkd(fails[p], expCount(p, TICKS, 0));
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
