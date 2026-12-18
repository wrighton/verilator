// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The solutions of a randomize() whose associative array holds other keys than at an earlier
// call hold for the keys it holds now (IEEE 1800-2023 7.8.6)

class Keys;
  rand bit [6:0] x;
  rand bit a[int];
  rand int k;
  constraint c {
    x < 4;
    a[k] == 1;
  }
endclass

module t;
  initial begin
    Keys p;
    int randomize_result;
    p = new;
    p.a[1] = 0;
    repeat (2) begin
      randomize_result = p.randomize();
      `checkd(randomize_result, 1);
      `checkd(p.k, 1);
    end
    p.a.delete(1);
    p.a[2] = 0;
    repeat (4) begin
      randomize_result = p.randomize();
      `checkd(randomize_result, 1);
      `checkd(p.k, 2);
      `checkd(p.a[2], 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
