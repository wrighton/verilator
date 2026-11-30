// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An attempt of an implication whose consequent has matches of several lengths, as of a
// repetition range, also of an empty match, passes once, at its first match (IEEE 1800-2023
// 16.14.1), which its pass action runs for, as does an attempt of a sequence property of matches
// of several lengths. The counts are those of a per-attempt reference.

module t (
    input clk
);
  localparam int END = 200;
  localparam int N = 12;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire c = crc[13] | crc[17];
  wire d = crc[21] | crc[25];
  int passes[N];
  int fails[N];
  int covers = 0;
  assert property (@(posedge clk) disable iff (cyc > END) c |-> a ##1 b [*0:1])
  begin
    if ($sampled(cyc) <= END) ++passes[0];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[0];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |=> a ##1 b [*0:1])
  begin
    if ($sampled(cyc) <= END) ++passes[1];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[1];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |-> a ##1 b [*1:2])
  begin
    if ($sampled(cyc) <= END) ++passes[2];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[2];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |-> a ##1 b [*0:3])
  begin
    if ($sampled(cyc) <= END) ++passes[3];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[3];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |-> ##2 (a ##1 b [*1:2]))
  begin
    if ($sampled(cyc) <= END) ++passes[4];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[4];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |-> a ##[1:2] b [*0:1])
  begin
    if ($sampled(cyc) <= END) ++passes[5];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[5];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |-> a ##0 (b [*0:1] ##1 d))
  begin
    if ($sampled(cyc) <= END) ++passes[6];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[6];
  end
  // Sequence properties
  assert property (@(posedge clk) disable iff (cyc > END) b ##1 a [*0:1])
  begin
    if ($sampled(cyc) <= END) ++passes[7];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[7];
  end
  assert property (@(posedge clk) disable iff (cyc > END) b ##1 a [*1:2])
  begin
    if ($sampled(cyc) <= END) ++passes[8];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[8];
  end
  assert property (@(posedge clk) disable iff (cyc > END) b ##1 a [*0:3])
  begin
    if ($sampled(cyc) <= END) ++passes[9];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[9];
  end
  assert property (@(posedge clk) disable iff (cyc > END) a [*0:1] ##1 b)
  begin
    if ($sampled(cyc) <= END) ++passes[10];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[10];
  end
  assert property (@(posedge clk) disable iff (cyc > END) b ##1 a [*0:2] ##1 d)
  begin
    if ($sampled(cyc) <= END) ++passes[11];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[11];
  end
  // Known limit: a cover of such a consequent is not counted by attempt: 135 hits, where
  // 101 attempts succeed
  cover property (@(posedge clk) disable iff (cyc > END) c |-> a ##1 b [*0:1])
  begin
    if ($sampled(cyc) <= END) ++covers;
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 10) begin
      `checkd(passes[0], 161);
      `checkd(fails[0], 40);
      `checkd(passes[1], 161);
      `checkd(fails[1], 39);
      `checkd(passes[2], 128);
      `checkd(fails[2], 73);
      `checkd(passes[3], 161);
      `checkd(fails[3], 40);
      `checkd(passes[4], 134);
      `checkd(fails[4], 65);
      `checkd(passes[5], 161);
      `checkd(fails[5], 40);
      `checkd(passes[6], 144);
      `checkd(fails[6], 57);
      `checkd(passes[7], 145);
      `checkd(fails[7], 56);
      `checkd(passes[8], 106);
      `checkd(fails[8], 94);
      `checkd(passes[9], 145);
      `checkd(fails[9], 56);
      `checkd(passes[10], 171);
      `checkd(fails[10], 30);
      `checkd(passes[11], 135);
      `checkd(fails[11], 65);
      `checkd(covers, 135);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
