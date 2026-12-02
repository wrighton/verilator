// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The size of an array within a foreach over it is that the size constraints solve, which the
// foreach constraints hold of, or randomize() fails (IEEE 1800-2023 18.5.7.1)

// verilog_format: off
`define stop $stop
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

class ForeachSize;
  rand bit [6:0] arr[];
  constraint c {
    arr.size() inside {[1 : 10]};
    foreach (arr[i]) arr.size() > 8;
  }
endclass

module t;
  initial begin
    // Each object's first randomize(), of an empty array
    repeat (20) begin
      automatic ForeachSize fs = new;
      if (fs.randomize() != 0) `check_range(fs.arr.size(), 9, 10);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
