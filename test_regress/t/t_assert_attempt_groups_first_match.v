// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The pass action and the cover of a first_match of matches of several lengths, at the end of a
// consequent or of a sequence property, or of an antecedent, run and count once for each
// attempt, at its first match (IEEE 1800-2023 16.9.8, 16.14.1, 16.14.3), as without the
// first_match. The counts are those of a per-attempt reference; the last rows are without it.
// Known limit: the merged path counts the passes of attempts ending on one tick once, so
// first_match(c[*1:3]) |=> d counts as c |=> d does: 115 passes, where 122 attempts pass

module t (
    input clk
);
  localparam int END = 150;
  localparam int N = 10;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire c = crc[13] | crc[17];
  wire d = crc[21] | crc[25];
  int passes[N];
  int fails[N];
  int covers[N];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> first_match((!b) [*1:2]))
  begin
    if ($sampled(cyc) <= END) ++passes[0];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[0];
  end
  cover property (@(posedge clk) disable iff (cyc > END) b |=> first_match((!b) [*1:2]))
  begin
    if ($sampled(cyc) <= END) ++covers[0];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |-> first_match(a ##[1:2] b))
  begin
    if ($sampled(cyc) <= END) ++passes[1];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[1];
  end
  cover property (@(posedge clk) disable iff (cyc > END) c |-> first_match(a ##[1:2] b))
  begin
    if ($sampled(cyc) <= END) ++covers[1];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |-> first_match(b [->1:2]))
  begin
    if ($sampled(cyc) <= END) ++passes[2];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[2];
  end
  cover property (@(posedge clk) disable iff (cyc > END) c |-> first_match(b [->1:2]))
  begin
    if ($sampled(cyc) <= END) ++covers[2];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |-> a ##1 first_match(b [*1:3]))
  begin
    if ($sampled(cyc) <= END) ++passes[3];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[3];
  end
  cover property (@(posedge clk) disable iff (cyc > END) c |-> a ##1 first_match(b [*1:3]))
  begin
    if ($sampled(cyc) <= END) ++covers[3];
  end
  assert property (@(posedge clk) disable iff (cyc > END) first_match(a ##1 b [*1:2]))
  begin
    if ($sampled(cyc) <= END) ++passes[4];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[4];
  end
  cover property (@(posedge clk) disable iff (cyc > END) first_match(a ##1 b [*1:2]))
  begin
    if ($sampled(cyc) <= END) ++covers[4];
  end
  assert property (@(posedge clk) disable iff (cyc > END) first_match(a ##[1:2] b) |-> d)
  begin
    if ($sampled(cyc) <= END) ++passes[5];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[5];
  end
  cover property (@(posedge clk) disable iff (cyc > END) first_match(a ##[1:2] b) |-> d)
  begin
    if ($sampled(cyc) <= END) ++covers[5];
  end
  assert property (@(posedge clk) disable iff (cyc > END) first_match(c [*1:3]) |=> d)
  begin
    if ($sampled(cyc) <= END) ++passes[6];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[6];
  end
  cover property (@(posedge clk) disable iff (cyc > END) first_match(c [*1:3]) |=> d)
  begin
    if ($sampled(cyc) <= END) ++covers[6];
  end
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (!b) [*1:2])
  begin
    if ($sampled(cyc) <= END) ++passes[7];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[7];
  end
  cover property (@(posedge clk) disable iff (cyc > END) b |=> (!b) [*1:2])
  begin
    if ($sampled(cyc) <= END) ++covers[7];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |-> a ##[1:2] b)
  begin
    if ($sampled(cyc) <= END) ++passes[8];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[8];
  end
  cover property (@(posedge clk) disable iff (cyc > END) c |-> a ##[1:2] b)
  begin
    if ($sampled(cyc) <= END) ++covers[8];
  end
  assert property (@(posedge clk) disable iff (cyc > END) c |=> d)
  begin
    if ($sampled(cyc) <= END) ++passes[9];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[9];
  end
  cover property (@(posedge clk) disable iff (cyc > END) c |=> d)
  begin
    if ($sampled(cyc) <= END) ++covers[9];
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 8) begin
      `checkd(passes[0], 68);
      `checkd(fails[0], 83);
      `checkd(covers[0], 28);
      `checkd(passes[1], 116);
      `checkd(fails[1], 35);
      `checkd(covers[1], 73);
      `checkd(passes[2], 150);
      `checkd(fails[2], 0);
      `checkd(covers[2], 107);
      `checkd(passes[3], 98);
      `checkd(fails[3], 53);
      `checkd(covers[3], 55);
      `checkd(passes[4], 81);
      `checkd(fails[4], 70);
      `checkd(covers[4], 81);
      `checkd(passes[5], 109);
      `checkd(fails[5], 41);
      `checkd(covers[5], 63);
      `checkd(passes[6], 115);
      `checkd(fails[6], 28);
      `checkd(covers[6], 79);
      `checkd(passes[7], 68);
      `checkd(fails[7], 83);
      `checkd(covers[7], 28);
      `checkd(passes[8], 116);
      `checkd(fails[8], 35);
      `checkd(covers[8], 73);
      `checkd(passes[9], 115);
      `checkd(fails[9], 28);
      `checkd(covers[9], 79);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
