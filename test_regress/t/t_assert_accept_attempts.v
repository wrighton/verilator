// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An accept_on accepts every attempt in flight, each running the pass action, also several on
// one tick (IEEE 1800-2023 16.12.14, 16.14.1). The counts are those of a per-attempt reference.

module t (
    input clk
);
  localparam int TICKS = 150;
  localparam int N = 4;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  wire a = crc[0] | crc[3];
  wire c = crc[13] | crc[17];
  wire d = crc[21] | crc[25];
  wire e = crc[29] | crc[33];
  wire r = crc[41] & crc[47];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  int passes[N];
  int fails[N];
  assert property (@(posedge clk) accept_on (r) (e |=> a)) ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) sync_accept_on (r) (e |-> (d ##1 a))) ++passes[1];
  else;
  assert property (@(posedge clk) accept_on (r) (d ##1 a)) ++passes[2];
  else;
  assert property (@(posedge clk) sync_accept_on (r) (e |-> (a ##2 c))) ++passes[3];
  else;

  // Sampled values of each tick
  bit ah[TICKS + 2], ch[TICKS + 2], dh[TICKS + 2], eh[TICKS + 2], rh[TICKS + 2];
  int ticks = 0;
  always @(posedge clk) begin
    if (ticks <= TICKS) begin
      ah[ticks] = a;
      ch[ticks] = c;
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
    if (rh[s]) return 1;
    case (p)
      0: begin
        if (!eh[s]) return 1;
        t = s + 1;
        if (t >= n) return -1;
        return int'(rh[t] || ah[t]);
      end
      1, 2: begin
        if (p == 1 && !eh[s]) return 1;
        if (!dh[s]) return 0;
        t = s + 1;
        if (t >= n) return -1;
        return int'(rh[t] || ah[t]);
      end
      3: begin
        if (!eh[s]) return 1;
        if (!ah[s]) return 0;
        t = s + 1;
        if (t >= n) return -1;
        if (rh[t]) return 1;
        t = s + 2;
        if (t >= n) return -1;
        return int'(rh[t] || ch[t]);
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
      for (int p = 0; p < N; ++p) `checkd(passes[p], expCount(p, TICKS, 1));
      `checkd(fails[0], expCount(0, TICKS, 0));
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
