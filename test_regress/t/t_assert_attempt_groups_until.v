// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An implication whose consequent is an until of booleans, weak or strong, also with '_with',
// passes and fails once for each attempt (IEEE 1800-2023 16.12.12), also after an antecedent of
// several matches, as of a ranged delay, a repetition range or a goto repetition range. The
// counts are those of a per-attempt reference.

module t (
    input clk
);
  localparam int END = 280;
  localparam int N = 6;
  localparam int M = 3;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] & crc[3];
  wire b = crc[5] | crc[9] | crc[11];
  wire c = crc[13] | crc[17];
  wire d = crc[21] & crc[25];
  int passes[N];
  int fails[N];
  int foFails[M];
  assert property (@(posedge clk) disable iff (cyc > END) (d ##[1:3] !c) |=> (b until a))
  begin
    if ($sampled(cyc) <= END) ++passes[0];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[0];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (d ##[1:3] !c) |-> (b until_with a))
  begin
    if ($sampled(cyc) <= END) ++passes[1];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[1];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (d [*1:2]) |=> (b s_until a))
  begin
    if ($sampled(cyc) <= END) ++passes[2];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[2];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (c [->1:2]) |-> (b until a))
  begin
    if ($sampled(cyc) <= END) ++passes[3];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[3];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (c [->1:2]) |=> (b s_until_with a))
  begin
    if ($sampled(cyc) <= END) ++passes[4];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[4];
  end
  assert property (@(posedge clk) disable iff (cyc > END) d |=> (b until a))
  begin
    if ($sampled(cyc) <= END) ++passes[5];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[5];
  end
  // Without a pass action
  assert property (@(posedge clk) disable iff (cyc > END) d |=> (b until a))
  else begin
    if ($sampled(cyc) <= END) ++foFails[0];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (d [*1:2]) |-> (b until_with a))
  else begin
    if ($sampled(cyc) <= END) ++foFails[1];
  end
  assert property (@(posedge clk) disable iff (cyc > END) (d ##[1:3] !c) |=> (b s_until a))
  else begin
    if ($sampled(cyc) <= END) ++foFails[2];
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 30) begin
      `checkd(passes[0], 270);
      `checkd(fails[0], 10);
      `checkd(passes[1], 264);
      `checkd(fails[1], 16);
      `checkd(passes[2], 260);
      `checkd(fails[2], 21);
      `checkd(passes[3], 167);
      `checkd(fails[3], 113);
      `checkd(passes[4], 147);
      `checkd(fails[4], 132);
      `checkd(passes[5], 260);
      `checkd(fails[5], 21);
      `checkd(foFails[0], 21);
      `checkd(foFails[1], 33);
      `checkd(foFails[2], 10);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
