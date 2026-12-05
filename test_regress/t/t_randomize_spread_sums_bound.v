// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Of 12 values of two runs, the sums of ways of each a little under the most counted of each
// value (15800 of 16384): drawn by runs
class Under;
  rand bit [15:0] v[12];
  constraint c {
    foreach (v[i])
    v[i] dist {
      0 :/ 50,
      [18056 : 22570] :/ 50
    };
    v.sum() with (32'(item)) == 121878;
  }
endclass

// Of 13 values, a little over it (16701): solved as before
class Over;
  rand bit [15:0] v[13];
  constraint c {
    foreach (v[i])
    v[i] dist {
      0 :/ 50,
      [20676 : 25845] :/ 50
    };
    v.sum() with (32'(item)) == 139560;
  }
endclass

module t;
  initial begin
    automatic Under u = new;
    automatic Over o = new;
    automatic int randomize_result;
    // Test: of either, the values hold
    for (int call = 0; call < 4; ++call) begin
      automatic int sum = 0;
      randomize_result = u.randomize();
      `checkd(randomize_result, 1);
      foreach (u.v[i]) begin
        if (u.v[i] != 0 && (u.v[i] < 18056 || u.v[i] > 22570)) `stop;
        sum += int'(u.v[i]);
      end
      `checkd(sum, 121878);
    end
    for (int call = 0; call < 4; ++call) begin
      automatic int sum = 0;
      randomize_result = o.randomize();
      `checkd(randomize_result, 1);
      foreach (o.v[i]) begin
        if (o.v[i] != 0 && (o.v[i] < 20676 || o.v[i] > 25845)) `stop;
        sum += int'(o.v[i]);
      end
      `checkd(sum, 139560);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
