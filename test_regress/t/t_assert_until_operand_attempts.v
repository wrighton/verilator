// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An until as an operand of a property 'and', 'or' or if/else, a consequent or a property,
// passes and fails once for each attempt (IEEE 1800-2023 16.12.8, 16.12.12), counted with a
// pass action and without one, as does an until after a fixed-length antecedent of one match.
// The counts are those of a per-attempt reference, the pass counts with the vacuous passes.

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
  // and until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> ((a) and ((b) until (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[0];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[0];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> ((a) and ((b) until (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[0];
  end
  // and of a sequence until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (((b) until (!d)) and ((a) ##1 (b))))
  begin
    if ($sampled(cyc) <= END) ++passes[1];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[1];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (((b) until (!d)) and ((a) ##1 (b))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[1];
  end
  // or until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (((b) until (!d)) or (a)))
  begin
    if ($sampled(cyc) <= END) ++passes[2];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[2];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (((b) until (!d)) or (a)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[2];
  end
  // or of untils until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (((b) until (!d)) or ((a) until (d))))
  begin
    if ($sampled(cyc) <= END) ++passes[3];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[3];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (((b) until (!d)) or ((a) until (d))))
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
  // if until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) ((b) until (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[6];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[6];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) ((b) until (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[6];
  end
  // top-level and until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (a) and ((b) until (!d)))
  begin
    if ($sampled(cyc) <= END) ++passes[7];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[7];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (a) and ((b) until (!d)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[7];
  end
  // top-level or until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((b) until (!d)) or (a))
  begin
    if ($sampled(cyc) <= END) ++passes[8];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[8];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((b) until (!d)) or (a))
  else begin
    if ($sampled(cyc) <= END) ++foFails[8];
  end
  // and until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> ((a) and ((b) until_with (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[9];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[9];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> ((a) and ((b) until_with (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[9];
  end
  // and of a sequence until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (((b) until_with (!d)) and ((a) ##1 (b))))
  begin
    if ($sampled(cyc) <= END) ++passes[10];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[10];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (((b) until_with (!d)) and ((a) ##1 (b))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[10];
  end
  // or until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (((b) until_with (!d)) or (a)))
  begin
    if ($sampled(cyc) <= END) ++passes[11];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[11];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (((b) until_with (!d)) or (a)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[11];
  end
  // or of untils until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (((b) until_with (!d)) or ((a) until_with (d))))
  begin
    if ($sampled(cyc) <= END) ++passes[12];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[12];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (((b) until_with (!d)) or ((a) until_with (d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[12];
  end
  // if else until_with, without a pass action, as a property if/else with one is unsupported
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) ((b) until_with (!d)) else (d)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[13];
  end
  // else until_with, without a pass action, as a property if/else with one is unsupported
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) (d) else ((b) until_with (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[14];
  end
  // if until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) ((b) until_with (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[15];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[15];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (if (a) ((b) until_with (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[15];
  end
  // top-level and until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (a) and ((b) until_with (!d)))
  begin
    if ($sampled(cyc) <= END) ++passes[16];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[16];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (a) and ((b) until_with (!d)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[16];
  end
  // top-level or until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((b) until_with (!d)) or (a))
  begin
    if ($sampled(cyc) <= END) ++passes[17];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[17];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((b) until_with (!d)) or (a))
  else begin
    if ($sampled(cyc) <= END) ++foFails[17];
  end
  // fusion antecedent
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((a) ##0 (b)) |=> ((c) until_with (!a)))
  begin
    if ($sampled(cyc) <= END) ++passes[18];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[18];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((a) ##0 (b)) |=> ((c) until_with (!a)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[18];
  end
  // one-cycle antecedent
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((a) ##1 (1'b1)) |=> ((c) until_with (!a)))
  begin
    if ($sampled(cyc) <= END) ++passes[19];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[19];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((a) ##1 (1'b1)) |=> ((c) until_with (!a)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[19];
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 20) begin
      `checkd(passes[0], 81);
      `checkd(fails[0], 57);
      `checkd(foFails[0], 57);
      `checkd(passes[1], 73);
      `checkd(fails[1], 65);
      `checkd(foFails[1], 65);
      `checkd(passes[2], 121);
      `checkd(fails[2], 17);
      `checkd(foFails[2], 17);
      `checkd(passes[3], 138);
      `checkd(fails[3], 0);
      `checkd(foFails[3], 0);
      `checkd(foFails[4], 34);
      `checkd(foFails[5], 41);
      `checkd(passes[6], 108);
      `checkd(fails[6], 30);
      `checkd(foFails[6], 30);
      `checkd(passes[7], 60);
      `checkd(fails[7], 78);
      `checkd(foFails[7], 78);
      `checkd(passes[8], 117);
      `checkd(fails[8], 21);
      `checkd(foFails[8], 21);
      `checkd(passes[9], 77);
      `checkd(fails[9], 61);
      `checkd(foFails[9], 61);
      `checkd(passes[10], 71);
      `checkd(fails[10], 67);
      `checkd(foFails[10], 67);
      `checkd(passes[11], 119);
      `checkd(fails[11], 19);
      `checkd(foFails[11], 19);
      `checkd(passes[12], 116);
      `checkd(fails[12], 22);
      `checkd(foFails[12], 22);
      `checkd(foFails[13], 38);
      `checkd(foFails[14], 43);
      `checkd(passes[15], 104);
      `checkd(fails[15], 34);
      `checkd(foFails[15], 34);
      `checkd(passes[16], 56);
      `checkd(fails[16], 82);
      `checkd(foFails[16], 82);
      `checkd(passes[17], 115);
      `checkd(fails[17], 23);
      `checkd(foFails[17], 23);
      `checkd(passes[18], 89);
      `checkd(fails[18], 47);
      `checkd(foFails[18], 47);
      `checkd(passes[19], 75);
      `checkd(fails[19], 59);
      `checkd(foFails[19], 59);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
