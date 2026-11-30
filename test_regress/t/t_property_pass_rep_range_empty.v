// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The passes and failures of implications into consequents of matches of several lengths, also
// of an empty match grouped next to a cycle delay (IEEE 1800-2023 16.9.2.1): each attempt passes
// once at its first match (16.12.6, 16.14.1). The counts are of a model of each attempt.
module t;
  bit clk = 0;
  always #5 clk = ~clk;
  localparam int END = 200;
  localparam int ROWS = 9;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire c = crc[13] | crc[17];
  wire d = crc[21] | crc[25];
  int passes[ROWS];
  int fails[ROWS];
  assert property (@(posedge clk) disable iff (cyc > END) c |-> (a ##0 (b [*0:1] ##1 d)))
    ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) disable iff (cyc > END) c |-> (a ##1 (b [*0:1] ##1 d)))
    ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) disable iff (cyc > END) c |-> (a ##0 (b [*0:2] ##1 d)))
    ++passes[2];
  else ++fails[2];
  assert property (@(posedge clk) disable iff (cyc > END) c |=> (a ##0 (b [*0:1] ##1 d)))
    ++passes[3];
  else ++fails[3];
  assert property (@(posedge clk) disable iff (cyc > END) c |-> (a ##0 ((##0 d) or (b ##1 d))))
    ++passes[4];
  else ++fails[4];
  assert property (@(posedge clk) disable iff (cyc > END) c |-> ((a ##0 d) or (a ##0 b ##1 d)))
    ++passes[5];
  else ++fails[5];
  assert property (@(posedge clk) disable iff (cyc > END) c |-> (a ##0 (b [*1:2] ##1 d)))
    ++passes[6];
  else ++fails[6];
  assert property (@(posedge clk) disable iff (cyc > END) c |-> (a ##1 (b [*0:1] ##0 d)))
    ++passes[7];
  else ++fails[7];
  assert property (@(posedge clk) disable iff (cyc > END) c |-> (a ##0 (b [=0:1] ##1 d)))
    ++passes[8];
  else ++fails[8];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 10) begin
      `checkd(passes[0], 144);
      `checkd(fails[0], 57);
      `checkd(passes[1], 147);
      `checkd(fails[1], 54);
      `checkd(passes[2], 149);
      `checkd(fails[2], 52);
      `checkd(passes[3], 145);
      `checkd(fails[3], 55);
      `checkd(passes[4], 144);
      `checkd(fails[4], 57);
      `checkd(passes[5], 144);
      `checkd(fails[5], 57);
      `checkd(passes[6], 122);
      `checkd(fails[6], 79);
      `checkd(passes[7], 108);
      `checkd(fails[7], 93);
      `checkd(passes[8], 155);
      `checkd(fails[8], 46);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
