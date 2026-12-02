// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A match item in a repetition range under a throughout runs at least once for each iteration of
// each attempt (IEEE 1800-2023 16.11), and, as a throughout only ends threads (16.9.9), no more
// often than without the throughout; the matching is that of its twin without the match item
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
  int calls[2], p = 0, f = 0, tp = 0, tf = 0;
  function automatic void fin(int k);
    ++calls[k];
  endfunction
  assert property (@(posedge clk) x throughout ((a, fin(0))[*1:2] ##1 b)) ++p;
  else ++f;
  assert property (@(posedge clk) (a, fin(1))[*1:2] ##1 b)
  else;
  assert property (@(posedge clk) x throughout (a[*1:2] ##1 b)) ++tp;
  else ++tf;
  // The iterations of all attempts: of the attempt of this tick, and of that of the tick before
  int iters = 0;
  bit ax1;
  always @(posedge clk) begin
    ax1 <= a && x;
    iters += int'(a && x) + int'(ax1 && a && x);
  end
  initial begin
    repeat (200) @(negedge clk);
    if (calls[0] < iters) begin
      $write("%%Error: calls=%0d iterations=%0d\n", calls[0], iters);
      `stop;
    end
    if (calls[0] > calls[1]) begin
      $write("%%Error: calls=%0d without the throughout=%0d\n", calls[0], calls[1]);
      `stop;
    end
    `checkd(p, tp);
    `checkd(f, tf);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
