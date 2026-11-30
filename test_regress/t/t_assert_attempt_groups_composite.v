// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The pass action and the cover of a sequence 'and' or 'intersect' of matches of several
// lengths, of a consequent or of a sequence property, run and count once for each attempt, at
// its first match (IEEE 1800-2023 16.9.5, 16.9.6, 16.14.1, 16.14.3). The counts are those of a
// per-attempt reference. An intersect of operands that never match fails each attempt, without a
// warning; one of operands with no common length warns that it never matches.

module t (
    input clk
);
  localparam int END = 150;
  localparam int N = 8;
  localparam int M = 5;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[1];
  wire b = crc[3] | crc[4];
  wire c = crc[5] ^ crc[7];
  wire d = crc[9] | crc[10];
  int passes[N + 1];
  int fails[N + 1];
  int covers[N + 1];
  int foFails[M];
  assert property (@(posedge clk) disable iff (cyc > END) c |-> (a ##1 b) intersect (d [*1:2] ##1 b))
  begin
    if ($sampled(cyc) <= END) ++passes[0];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[0];
  end
  cover property (@(posedge clk) disable iff (cyc > END) c |-> (a ##1 b) intersect (d [*1:2] ##1 b))
  begin
    if ($sampled(cyc) <= END) ++covers[0];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |-> (a ##1 b) and (d ##[1:2] b))
  begin
    if ($sampled(cyc) <= END) ++passes[1];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[1];
  end
  cover property (@(posedge clk) disable iff (cyc > END) c |-> (a ##1 b) and (d ##[1:2] b))
  begin
    if ($sampled(cyc) <= END) ++covers[1];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |-> ((a ##1 b) and (d ##1 b [*1:2])))
  begin
    if ($sampled(cyc) <= END) ++passes[2];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[2];
  end
  cover property (@(posedge clk) disable iff (cyc > END) c |-> ((a ##1 b) and (d ##1 b [*1:2])))
  begin
    if ($sampled(cyc) <= END) ++covers[2];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |-> ((a ##1 b ##1 1) intersect (d ##[1:2] b)))
  begin
    if ($sampled(cyc) <= END) ++passes[3];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[3];
  end
  cover property (@(posedge clk) disable iff (cyc > END) c |-> ((a ##1 b ##1 1) intersect (d ##[1:2] b)))
  begin
    if ($sampled(cyc) <= END) ++covers[3];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b) intersect (d ##1 b))
  begin
    if ($sampled(cyc) <= END) ++passes[4];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[4];
  end
  cover property (@(posedge clk) disable iff (cyc > END) (a ##1 b) intersect (d ##1 b))
  begin
    if ($sampled(cyc) <= END) ++covers[4];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b [*0:1]) and (d ##1 b))
  begin
    if ($sampled(cyc) <= END) ++passes[5];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[5];
  end
  cover property (@(posedge clk) disable iff (cyc > END) (a ##1 b [*0:1]) and (d ##1 b))
  begin
    if ($sampled(cyc) <= END) ++covers[5];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b [*1:2]) intersect (d ##1 b ##1 1))
  begin
    if ($sampled(cyc) <= END) ++passes[6];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[6];
  end
  cover property (@(posedge clk) disable iff (cyc > END) (a ##1 b [*1:2]) intersect (d ##1 b ##1 1))
  begin
    if ($sampled(cyc) <= END) ++covers[6];
  end
  assert property (@(posedge clk) disable iff (cyc > END) ((1 ##1 0) or (1 ##1 0)) intersect (1 ##1 1))
  begin
    if ($sampled(cyc) <= END) ++passes[7];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[7];
  end
  cover property (@(posedge clk) disable iff (cyc > END) ((1 ##1 0) or (1 ##1 0)) intersect (1 ##1 1))
  begin
    if ($sampled(cyc) <= END) ++covers[7];
  end
  // No common length of its operands
  // verilator lint_off NEVERMATCH
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b) intersect (a ##2 b))
  begin
    if ($sampled(cyc) <= END) ++passes[8];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[8];
  end
  cover property (@(posedge clk) disable iff (cyc > END) (a ##1 b) intersect (a ##2 b))
  begin
    if ($sampled(cyc) <= END) ++covers[8];
  end
  // verilator lint_on NEVERMATCH
  // Known limit: without a pass action these are lowered as before, whose failures of an
  // attempt may be missed
  assert property (@(posedge clk) disable iff (cyc > END) c |-> ((a ##1 b) and (d ##1 b [*1:2])))
  else begin
    if ($sampled(cyc) <= END) ++foFails[0];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |-> ((a ##1 b ##1 1) intersect (d ##[1:2] b)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[1];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b) intersect (d ##1 b))
  else begin
    if ($sampled(cyc) <= END) ++foFails[2];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b [*0:1]) and (d ##1 b))
  else begin
    if ($sampled(cyc) <= END) ++foFails[3];
  end
  assert property (@(posedge clk) disable iff (cyc > END) ((1 ##1 0) or (1 ##1 0)) intersect (1 ##1 1))
  else begin
    if ($sampled(cyc) <= END) ++foFails[4];
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 8) begin
      `checkd(passes[0], 109);
      `checkd(fails[0], 42);
      `checkd(covers[0], 37);
      `checkd(passes[1], 109);
      `checkd(fails[1], 42);
      `checkd(covers[1], 37);
      `checkd(passes[2], 109);
      `checkd(fails[2], 42);
      `checkd(covers[2], 37);
      `checkd(passes[3], 104);
      `checkd(fails[3], 47);
      `checkd(covers[3], 32);
      `checkd(passes[4], 62);
      `checkd(fails[4], 89);
      `checkd(covers[4], 62);
      `checkd(passes[5], 62);
      `checkd(fails[5], 89);
      `checkd(covers[5], 62);
      `checkd(passes[6], 53);
      `checkd(fails[6], 98);
      `checkd(covers[6], 53);
      `checkd(passes[7], 0);
      `checkd(fails[7], 150);
      `checkd(covers[7], 0);
      `checkd(passes[8], 0);
      `checkd(fails[8], 151);
      `checkd(covers[8], 0);
      `checkd(foFails[0], 11);  // 42 attempts fail
      `checkd(foFails[1], 45);  // 47 attempts fail
      `checkd(foFails[2], 81);  // 89 attempts fail
      `checkd(foFails[3], 27);  // 89 attempts fail
      `checkd(foFails[4], 0);  // 150 attempts fail
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
