// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An abort over an s_eventually or until of booleans, under an implication or if, or over one,
// fails or passes each attempt once, vacuous ones included (IEEE 1800-2023 16.12.7, 16.12.12,
// 16.12.13, 16.12.14, 16.14.1), against a model of the attempts
module t (
    input clk
);
  int cyc = 0;
  bit [31:0] crc = 32'h1;
  bit a, b, c, r;
  localparam int N = 7;  // Properties
  localparam int CYCLES = 100;
  int fails[N], passes[N], expFails[N], expPasses[N];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[30:0], crc[31] ^ crc[21] ^ crc[1] ^ crc[0]};
    a <= crc[0];
    b <= crc[3] & crc[5];
    c <= crc[7] | crc[9];
    r <= crc[11] & crc[13];
    if (cyc == CYCLES - 1) begin
      for (int i = 0; i < N; ++i) begin
        `checkd(fails[i], expFails[i]);
        `checkd(passes[i], expPasses[i]);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  assert property (@(posedge clk) a |-> sync_reject_on (r) (s_eventually b)) ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) sync_reject_on (r) (a |-> s_eventually b)) ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) sync_reject_on (r) (if (c) s_eventually b)) ++passes[2];
  else ++fails[2];
  assert property (@(posedge clk) r |-> sync_reject_on (r) (s_eventually b)) ++passes[3];
  else ++fails[3];
  assert property (@(posedge clk) a |-> sync_accept_on (r) (s_eventually b)) ++passes[4];
  else ++fails[4];
  assert property (@(posedge clk) if (c) sync_reject_on (r) (s_eventually b)) ++passes[5];
  else ++fails[5];
  assert property (@(posedge clk) a |-> sync_reject_on (r) (1 until b)) ++passes[6];
  else ++fails[6];

  // The model: of each property, its condition (a, c or r), whether the abort is over the
  // implication or if, and whether it accepts
  int condOf[N] = '{0, 0, 1, 2, 0, 1, 0};
  bit overCond[N] = '{0, 1, 1, 0, 0, 0, 0};
  bit accepts[N] = '{0, 0, 0, 0, 1, 0, 0};
  int inFlight[N];  // Attempts waiting for b
  always @(posedge clk) begin
    for (int p = 0; p < N; ++p) begin
      bit cond;
      cond = condOf[p] == 0 ? a : condOf[p] == 1 ? c : r;
      // A new attempt joins those in flight unless it ends on its first tick
      if (!cond && !(overCond[p] && r)) begin
        ++expPasses[p];
      end else begin
        ++inFlight[p];
      end
      if (r) begin
        if (accepts[p]) expPasses[p] += inFlight[p];
        else expFails[p] += inFlight[p];
        inFlight[p] = 0;
      end else if (b) begin
        expPasses[p] += inFlight[p];
        inFlight[p] = 0;
      end
    end
  end
endmodule
