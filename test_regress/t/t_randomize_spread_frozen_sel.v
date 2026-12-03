// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

typedef enum int {
  S_A,
  S_B,
  S_C
} sel_e;

// The selector of a chain choosing the range of each element, with rand_mode off, or with
// its dist turned off
class Frozen;
  rand sel_e sel;
  rand int arr[80];
  constraint c_sel {sel dist {S_A := 1, S_B := 1, S_C := 1};}
  constraint c_arr {
    if (sel == S_A) foreach (arr[i]) arr[i] inside {[0 : 9]};
    else if (sel == S_B) foreach (arr[i]) arr[i] dist {[100 : 109] :/ 1, [200 : 209] :/ 1};
    else foreach (arr[i]) arr[i] inside {[300 : 309]};
  }
endclass

module t;
  int lo[3] = '{0, 100, 300};
  int hi[3] = '{9, 209, 309};
  initial begin
    automatic Frozen o = new;
    o.sel.rand_mode(0);
    for (int n = 0; n < 30; ++n) begin
      o.sel = sel_e'(n % 3);
      if (o.randomize() != 1) `stop;
      if (o.sel != sel_e'(n % 3)) `stop;
      foreach (o.arr[i]) `check_range(o.arr[i], lo[o.sel], hi[o.sel]);
    end
    o.sel.rand_mode(1);
    o.c_sel.constraint_mode(0);
    for (int n = 0; n < 3; ++n) begin
      if (o.randomize() != 1) `stop;
      foreach (o.arr[i]) `check_range(o.arr[i], lo[o.sel], hi[o.sel]);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
