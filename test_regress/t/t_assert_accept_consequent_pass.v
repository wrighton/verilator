// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An accept_on in the consequent of an implication of an assertion with a pass action, after
// an antecedent of more than one tick, fails its attempts as each fails (IEEE 1800-2023
// 16.12.14, 16.14.1). The counts are those of a per-attempt reference.

module t (
    input clk
);
  localparam int TICKS = 150;
  localparam int N = 5;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  wire a = crc[0] | crc[9];
  wire b = crc[4] | crc[17];
  wire c = crc[8] | crc[23];
  wire d = crc[12] | crc[30];
  wire r = crc[20] & crc[41];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  int passes[N];
  int fails[N];
  assert property (@(posedge clk) a ##1 b |-> accept_on (r) (c |-> d)) ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) a ##2 b |-> accept_on (r) (c |-> d)) ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) a ##1 b |-> accept_on (r) (c |=> d)) ++passes[2];
  else ++fails[2];
  assert property (@(posedge clk) a ##1 b |=> accept_on (r) (c ##[1:2] d)) ++passes[3];
  else ++fails[3];
  assert property (@(posedge clk) a ##1 b |=> accept_on (r) (c |-> d)) ++passes[4];
  else ++fails[4];

  // Sampled values of each tick
  bit ah[TICKS + 6], bh[TICKS + 6], ch[TICKS + 6], dh[TICKS + 6], rh[TICKS + 6];
  always @(posedge clk) begin
    if (cyc <= TICKS + 5) begin
      ah[cyc] = a;
      bh[cyc] = b;
      ch[cyc] = c;
      dh[cyc] = d;
      rh[cyc] = r;
    end
  end

  // Whether the attempt of property p started on tick s fails, and the tick it fails on
  function automatic bit failsAt(int p, int s, output int t);
    int e;
    t = s;
    if (!ah[s]) return 0;
    e = s + (p == 1 ? 2 : 1);
    if (!bh[e]) return 0;
    case (p)
      0, 1: begin
        t = e;
        return !rh[e] && ch[e] && !dh[e];
      end
      2: begin
        if (rh[e] || !ch[e]) return 0;
        t = e + 1;
        return !rh[t] && !dh[t];
      end
      3: begin
        t = e + 1;
        if (rh[t]) return 0;
        if (!ch[t]) return 1;
        if (rh[t + 1] || dh[t + 1]) return 0;
        t = t + 2;
        return !rh[t] && !dh[t];
      end
      default: begin
        t = e + 1;
        return !rh[t] && ch[t] && !dh[t];
      end
    endcase
  endfunction

  always @(negedge clk) begin
    if (cyc == TICKS) begin
      for (int p = 0; p < N; ++p) begin
        automatic int expFails = 0;
        for (int s = 0; s < TICKS; ++s) begin
          int t;
          if (failsAt(p, s, t) && t < TICKS) ++expFails;
        end
        `checkd(fails[p], expFails);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
