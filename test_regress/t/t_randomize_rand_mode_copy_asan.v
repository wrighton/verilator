// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

// A shallow copy keeps its own rand_mode state once the original is freed

class Copied;
  rand bit [6:0] a;
  rand bit [6:0] b;
  constraint c {
    a < 7'd100;
    b < 7'd100;
  }
endclass

module t;
  initial begin
    Copied orig;
    Copied copy;
    bit [1:0] changed;
    int randomize_result;
    orig = new;
    orig.b.rand_mode(0);
    randomize_result = orig.randomize();
    `checkd(randomize_result, 1);
    copy = new orig;
    orig = null;
    #1;  // The original is freed
    copy.b.rand_mode(1);
    changed = '0;
    repeat (20) begin
      copy.a = 7'd50;
      copy.b = 7'd50;
      randomize_result = copy.randomize();
      `checkd(randomize_result, 1);
      changed |= {copy.a != 7'd50, copy.b != 7'd50};
    end
    `checkd(changed, 2'b11);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
