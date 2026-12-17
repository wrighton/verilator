// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A match item call reading a local variable of the sequence runs once for each match of its
// step (IEEE 1800-2023 16.10, 16.11)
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
  int calls = 0, vsum = 0, nmatch = 0, msum = 0, p = 0, f = 0, tp = 0, tf = 0;
  function automatic void fv(int v);
    ++calls;
    vsum += v;
  endfunction
  sequence s_loc;
    int v;
    (a, v = cyc) ##1 (b, fv(v));
  endsequence
  assert property (@(posedge clk) s_loc |-> c) ++p;
  else ++f;
  // Its twin without the match items
  assert property (@(posedge clk) a ##1 b |-> c) ++tp;
  else ++tf;
  bit a1;
  int cyc1;
  always @(posedge clk) begin
    a1 <= a;
    cyc1 <= cyc;
    if (a1 && b) begin
      ++nmatch;
      msum += cyc1;
    end
  end
  initial begin
    repeat (200) @(negedge clk);
    `checkd(calls, nmatch);
    `checkd(vsum, msum);
    `checkd(p, tp);
    `checkd(f, tf);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
