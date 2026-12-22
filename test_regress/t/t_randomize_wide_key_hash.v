// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A randomize() with a variable wider than 64 bits held to an interval and an associative array
// read at a random index: after the array's keys change, every solution holds the element at the
// index it picks to 1 (IEEE 1800-2023 7.8.6, 18.5, 18.6.1). The new keys are chosen so that a key of
// the earlier solutions by a 64-bit hash of the keys does not tell the two sets apart.

class Keys;
  rand bit [1171:0] x;
  rand bit a[int];
  rand int k;
  bit [1171:0] B;
  constraint c {
    x inside {[B:B+3]};
    a[k] == 1;
  }
endclass

module t;
  initial begin
    Keys p;
    int randomize_result;
    p = new;
    p.B = 1172'(1) << 1152;
    p.B += 2;
    p.a[1] = 0;
    p.a[2] = 0;
    repeat (4) begin
      randomize_result = p.randomize();
      `checkd(randomize_result, 1);
      `checkd(p.a[p.k], 1);
    end
    p.a.delete();
    p.a[96] = 0;
    p.a[970092776] = 0;
    repeat (8) begin
      randomize_result = p.randomize();
      `checkd(randomize_result, 1);
      `checkd(p.a.exists(p.k), 1);
      `checkd(p.a[p.k], 1);
      `checkd(p.a.num(), 2);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
