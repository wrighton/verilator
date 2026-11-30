// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A negated until, a consequent or a property, an until under a property if, and a top-level
// until of a sampled value function, pass and fail once for each attempt (IEEE 1800-2023
// 16.12.3, 16.12.8, 16.12.12), counted with a pass action and without one. The counts are
// those of a per-attempt reference, the pass counts with the vacuous passes.

module t (
    input clk
);
  localparam int END = 140;
  localparam int N = 20;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire c = crc[13] | crc[17];
  wire d = crc[21] | crc[25];
  int passes[N];
  int fails[N];
  int foFails[N];
  // negated until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (not ((b) until (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[0];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[0];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (not ((b) until (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[0];
  end
  // top-level negated until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) not ((b) until (!d)))
  begin
    if ($sampled(cyc) <= END) ++passes[1];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[1];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) not ((b) until (!d)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[1];
  end
  // if until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) ((b) until (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[2];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[2];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) ((b) until (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[2];
  end
  // sampled value until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) until ($stable(c)))
  begin
    if ($sampled(cyc) <= END) ++passes[3];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[3];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) until ($stable(c)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[3];
  end
  // if else until, without a pass action, as a property if/else with one is unsupported
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) ((b) until (!d)) else (d)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[4];
  end
  // else until, without a pass action, as a property if/else with one is unsupported
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) (d) else ((b) until (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[5];
  end
  // negated s_until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (not ((b) s_until (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[6];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[6];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (not ((b) s_until (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[6];
  end
  // top-level negated s_until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) not ((b) s_until (!d)))
  begin
    if ($sampled(cyc) <= END) ++passes[7];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[7];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) not ((b) s_until (!d)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[7];
  end
  // if s_until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) ((b) s_until (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[8];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[8];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) ((b) s_until (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[8];
  end
  // sampled value s_until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) s_until ($stable(c)))
  begin
    if ($sampled(cyc) <= END) ++passes[9];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[9];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) s_until ($stable(c)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[9];
  end
  // negated until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (not ((b) until_with (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[10];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[10];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (not ((b) until_with (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[10];
  end
  // top-level negated until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) not ((b) until_with (!d)))
  begin
    if ($sampled(cyc) <= END) ++passes[11];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[11];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) not ((b) until_with (!d)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[11];
  end
  // if until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) ((b) until_with (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[12];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[12];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) ((b) until_with (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[12];
  end
  // sampled value until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) until_with ($stable(c)))
  begin
    if ($sampled(cyc) <= END) ++passes[13];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[13];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) until_with ($stable(c)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[13];
  end
  // if else until_with, without a pass action, as a property if/else with one is unsupported
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) ((b) until_with (!d)) else (d)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[14];
  end
  // else until_with, without a pass action, as a property if/else with one is unsupported
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) (d) else ((b) until_with (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[15];
  end
  // negated s_until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (not ((b) s_until_with (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[16];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[16];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (not ((b) s_until_with (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[16];
  end
  // top-level negated s_until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) not ((b) s_until_with (!d)))
  begin
    if ($sampled(cyc) <= END) ++passes[17];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[17];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) not ((b) s_until_with (!d)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[17];
  end
  // if s_until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) ((b) s_until_with (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[18];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[18];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) ((b) s_until_with (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[18];
  end
  // sampled value s_until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) s_until_with ($stable(c)))
  begin
    if ($sampled(cyc) <= END) ++passes[19];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[19];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) s_until_with ($stable(c)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[19];
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 20) begin
      `checkd(passes[0], 86);
      `checkd(fails[0], 52);
      `checkd(foFails[0], 52);
      `checkd(passes[1], 63);
      `checkd(fails[1], 75);
      `checkd(foFails[1], 75);
      `checkd(passes[2], 108);
      `checkd(fails[2], 30);
      `checkd(foFails[2], 30);
      `checkd(passes[3], 90);
      `checkd(fails[3], 48);
      `checkd(foFails[3], 48);
      `checkd(foFails[4], 34);
      `checkd(foFails[5], 41);
      `checkd(passes[6], 86);
      `checkd(fails[6], 52);
      `checkd(foFails[6], 52);
      `checkd(passes[7], 63);
      `checkd(fails[7], 75);
      `checkd(foFails[7], 75);
      `checkd(passes[8], 108);
      `checkd(fails[8], 30);
      `checkd(foFails[8], 30);
      `checkd(passes[9], 90);
      `checkd(fails[9], 48);
      `checkd(foFails[9], 48);
      `checkd(passes[10], 92);
      `checkd(fails[10], 46);
      `checkd(foFails[10], 46);
      `checkd(passes[11], 69);
      `checkd(fails[11], 69);
      `checkd(foFails[11], 69);
      `checkd(passes[12], 104);
      `checkd(fails[12], 34);
      `checkd(foFails[12], 34);
      `checkd(passes[13], 20);
      `checkd(fails[13], 118);
      `checkd(foFails[13], 118);
      `checkd(foFails[14], 38);
      `checkd(foFails[15], 43);
      `checkd(passes[16], 92);
      `checkd(fails[16], 46);
      `checkd(foFails[16], 46);
      `checkd(passes[17], 69);
      `checkd(fails[17], 69);
      `checkd(foFails[17], 69);
      `checkd(passes[18], 104);
      `checkd(fails[18], 34);
      `checkd(foFails[18], 34);
      `checkd(passes[19], 20);
      `checkd(fails[19], 118);
      `checkd(foFails[19], 118);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
