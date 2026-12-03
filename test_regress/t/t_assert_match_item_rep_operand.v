// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Assertions of match items of the operand of a repetition range run, and match as their twins
// without them (IEEE 1800-2023 16.11)
/* verilator lint_off SIDEEFFECT */
module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end
  wire a = crc[0];
  wire b = crc[5];
  wire c = crc[9] | crc[12];
  wire x = crc[22] | crc[3];
  int calls[2], p[3], f[3], tp[3], tf[3];
  function automatic void fin(int k);
    ++calls[k];
  endfunction
  assert property (@(posedge clk) (a, fin(0))[*1:3] ##1 b) ++p[0];
  else ++f[0];
  assert property (@(posedge clk) (a, fin(1))[*1:2] ##1 (b, fin(1))) ++p[1];
  else ++f[1];
  assert property (@(posedge clk) c |-> (a, fin(0))[*1:3] ##1 b) ++p[2];
  else ++f[2];
  assert property (@(posedge clk) a[*1:3] ##1 b) ++tp[0];
  else ++tf[0];
  assert property (@(posedge clk) a[*1:2] ##1 b) ++tp[1];
  else ++tf[1];
  assert property (@(posedge clk) c |-> a[*1:3] ##1 b) ++tp[2];
  else ++tf[2];
  initial begin
    repeat (200) @(negedge clk);
    for (int i = 0; i < 3; ++i) begin
      `checkd(p[i], tp[i]);
      `checkd(f[i], tf[i]);
    end
    if (calls[0] == 0 || calls[1] == 0) `stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
