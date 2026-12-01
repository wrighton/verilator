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
// its first match (IEEE 1800-2023 16.9.5, 16.9.6, 16.14.1, 16.14.3), the pass statement of a cover
// of an implication also on a vacuous success, as the pass action, and an attempt of one fails
// once, also without a pass action. The counts are those of a per-attempt reference. An
// intersect of operands that never match fails each attempt, without a warning; one of operands
// with no common length warns that it never matches.

module t (
    input clk
);
  localparam int END = 150;
  localparam int N = 12;
  localparam int M = 14;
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
  assert property (@(posedge clk) disable iff (cyc > END) (b [*0:1] ##1 a) and (d ##1 b))
  begin
    if ($sampled(cyc) <= END) ++passes[8];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[8];
  end
  cover property (@(posedge clk) disable iff (cyc > END) (b [*0:1] ##1 a) and (d ##1 b))
  begin
    if ($sampled(cyc) <= END) ++covers[8];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b [*0:1]) and (d ##1 b) and (c ##[0:1] a))
  begin
    if ($sampled(cyc) <= END) ++passes[9];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[9];
  end
  cover property (@(posedge clk) disable iff (cyc > END) (a ##1 b [*0:1]) and (d ##1 b) and (c ##[0:1] a))
  begin
    if ($sampled(cyc) <= END) ++covers[9];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (1 ##[1:2] b) and c)
  begin
    if ($sampled(cyc) <= END) ++passes[10];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[10];
  end
  cover property (@(posedge clk) disable iff (cyc > END) (1 ##[1:2] b) and c)
  begin
    if ($sampled(cyc) <= END) ++covers[10];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (a ##2 (b ##[1:3] c)) intersect (d ##[3:5] a))
  begin
    if ($sampled(cyc) <= END) ++passes[11];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[11];
  end
  cover property (@(posedge clk) disable iff (cyc > END) (a ##2 (b ##[1:3] c)) intersect (d ##[3:5] a))
  begin
    if ($sampled(cyc) <= END) ++covers[11];
  end
  // No common length of its operands
  // verilator lint_off NEVERMATCH
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b) intersect (a ##2 b))
  begin
    if ($sampled(cyc) <= END) ++passes[12];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[12];
  end
  cover property (@(posedge clk) disable iff (cyc > END) (a ##1 b) intersect (a ##2 b))
  begin
    if ($sampled(cyc) <= END) ++covers[12];
  end
  // verilator lint_on NEVERMATCH
  // Without a pass action, also counted by attempt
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
  assert property (@(posedge clk) disable iff (cyc > END) (b [*0:1] ##1 a) and (d ##1 b))
  else begin
    if ($sampled(cyc) <= END) ++foFails[5];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b [*0:1]) and (d ##1 b) and (c ##[0:1] a))
  else begin
    if ($sampled(cyc) <= END) ++foFails[6];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b) and (d ##1 b))
  else begin
    if ($sampled(cyc) <= END) ++foFails[7];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |-> ((a ##1 b) and (d ##2 b)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[8];
  end
  assert property (@(posedge clk) disable iff (cyc > END) ((a ##1 b) or (b ##1 a)) intersect (c ##1 c))
  else begin
    if ($sampled(cyc) <= END) ++foFails[9];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (1 ##[1:2] b) and c)
  else begin
    if ($sampled(cyc) <= END) ++foFails[10];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c and (1 ##[1:2] b))
  else begin
    if ($sampled(cyc) <= END) ++foFails[11];
  end
  assert property (@(posedge clk) disable iff (cyc > END) d |-> ((1 ##[1:2] b) and c))
  else begin
    if ($sampled(cyc) <= END) ++foFails[12];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (a ##2 (b ##[1:3] c)) intersect (d ##[3:5] a))
  else begin
    if ($sampled(cyc) <= END) ++foFails[13];
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 8) begin
      `checkd(passes[0], 109);
      `checkd(fails[0], 42);
      `checkd(covers[0], passes[0]);
      `checkd(passes[1], 109);
      `checkd(fails[1], 42);
      `checkd(covers[1], passes[1]);
      `checkd(passes[2], 109);
      `checkd(fails[2], 42);
      `checkd(covers[2], passes[2]);
      `checkd(passes[3], 104);
      `checkd(fails[3], 47);
      `checkd(covers[3], passes[3]);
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
      `checkd(passes[8], 68);
      `checkd(fails[8], 82);
      `checkd(covers[8], 68);
      `checkd(passes[9], 37);
      `checkd(fails[9], 114);
      `checkd(covers[9], 37);
      `checkd(passes[10], 71);
      `checkd(fails[10], 79);
      `checkd(covers[10], 71);
      `checkd(passes[11], 41);
      `checkd(fails[11], 109);
      `checkd(covers[11], 41);
      `checkd(passes[12], 0);
      `checkd(fails[12], 151);
      `checkd(covers[12], 0);
      `checkd(foFails[0], 42);
      `checkd(foFails[1], 47);
      `checkd(foFails[2], 89);
      `checkd(foFails[3], 89);
      `checkd(foFails[4], 150);
      `checkd(foFails[5], 82);
      `checkd(foFails[6], 114);
      `checkd(foFails[7], 89);
      `checkd(foFails[8], 47);
      `checkd(foFails[9], 122);
      `checkd(foFails[10], 79);
      `checkd(foFails[11], 79);
      `checkd(foFails[12], 60);
      `checkd(foFails[13], 109);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
