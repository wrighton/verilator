// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Implications whose antecedent has a consecutive repetition with an empty match, as
// first_match of a bounded ranged delay is written out, pass and fail per attempt
// (IEEE 1800-2023 16.9.2.1, 16.12.7). The counts of the actions up to cycle 280 are
// those of a per-attempt reference model over the same stimulus.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[1], b = crc[3] & crc[4];
  wire c = crc[5] ^ crc[7], d = crc[9] | crc[11];
  int passes[9];
  int fails[9];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  // verilog_format: off
  assert property (@(posedge clk) first_match(c ##[1:2] a) |=> d)
  begin
    if ($sampled(cyc) < 280) ++passes[0];
  end
  else begin
    if ($sampled(cyc) < 280) ++fails[0];
  end
  assert property (@(posedge clk) first_match(c ##[1:2] a) |-> d)
  begin
    if ($sampled(cyc) < 280) ++passes[1];
  end
  else begin
    if ($sampled(cyc) < 280) ++fails[1];
  end
  assert property (@(posedge clk) b ##1 first_match(c ##[0:2] a) |=> d)
  begin
    if ($sampled(cyc) < 280) ++passes[2];
  end
  else begin
    if ($sampled(cyc) < 280) ++fails[2];
  end
  assert property (@(posedge clk) a [* 0:1] ##1 b |=> d)
  begin
    if ($sampled(cyc) < 280) ++passes[3];
  end
  else begin
    if ($sampled(cyc) < 280) ++fails[3];
  end
  assert property (@(posedge clk) c ##1 a [* 0:2] ##1 b |=> d)
  begin
    if ($sampled(cyc) < 280) ++passes[4];
  end
  else begin
    if ($sampled(cyc) < 280) ++fails[4];
  end
  assert property (@(posedge clk) a [* 0:2] ##1 b |-> c ##1 d)
  begin
    if ($sampled(cyc) < 280) ++passes[5];
  end
  else begin
    if ($sampled(cyc) < 280) ++fails[5];
  end
  assert property (@(posedge clk) a [* 0:1] ##1 b |=> d)
  else begin
    if ($sampled(cyc) < 280) ++fails[6];
  end
  assert property (@(posedge clk) first_match(c ##[1:$] a) |=> d)
  begin
    if ($sampled(cyc) < 280) ++passes[7];
  end
  else begin
    if ($sampled(cyc) < 280) ++fails[7];
  end
  assert property (@(posedge clk) (b or (a ##1 b)) |=> d)
  begin
    if ($sampled(cyc) < 280) ++passes[8];
  end
  else begin
    if ($sampled(cyc) < 280) ++fails[8];
  end
  // verilog_format: on

  localparam int EXP_PASSES[9] = '{250, 247, 270, 245, 257, 187, 0, 244, 245};
  localparam int EXP_FAILS[9] = '{29, 32, 9, 33, 21, 93, 33, 35, 33};
  always @(negedge clk) begin
    if (cyc == 300) begin
      for (int i = 0; i < 9; ++i) begin
        if (passes[i] != EXP_PASSES[i] || fails[i] != EXP_FAILS[i]) begin
          $write("%%Error: row %0d passes %0d exp %0d fails %0d exp %0d\n", i,
                 passes[i], EXP_PASSES[i], fails[i], EXP_FAILS[i]);
          $stop;
        end
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
