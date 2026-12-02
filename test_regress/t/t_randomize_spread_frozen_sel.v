// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
// verilog_format: on

// Constraints that a selector chooses for the elements, with its rand_mode or its dist off

class Cls;
  rand int sel;
  rand bit [15:0] arr[70];
  constraint c_sel {sel dist {1 := 1, 2 := 2, 3 := 3};}
  constraint c_legal {sel inside {1, 2, 3};}
  constraint c_arr {
    if (sel == 1) foreach (arr[i]) arr[i] inside {[30:69]};
    else if (sel == 2) foreach (arr[i]) arr[i] inside {[400:499]};
    // Elements with a dist of two ranges
    else foreach (arr[i]) arr[i] dist {[7000:7499] :/ 1, [8000:8499] :/ 3};
  }
endclass

module t;
  localparam int N = 60;

  Cls obj;
  int quart[4];

  // What a selector value allows an element; its quarter (for 3: the halves of each range)
  function automatic int part(int sel, bit [15:0] v);
    case (sel)
      1: return v >= 30 && v <= 69 ? (int'(v) - 30) / 10 : -1;
      2: return v >= 400 && v <= 499 ? (int'(v) - 400) / 25 : -1;
      3: return v >= 7000 && v <= 7499 ? (int'(v) - 7000) / 250
              : v >= 8000 && v <= 8499 ? 2 + (int'(v) - 8000) / 250 : -1;
      default: return -1;
    endcase
  endfunction

  // Every element allowed by the selector's value; counted by quarters
  task automatic check_elems();
    foreach (obj.arr[i]) begin
      int k = part(obj.sel, obj.arr[i]);
      if (k < 0) `stop;
      quart[k]++;
    end
  endtask

  // Elements spread over the value's range (for 3, 1 : 1 : 3 : 3)
  // Chi-square, 3 degrees of freedom; a correct draw exceeds 30.7 with probability 1e-6
  task automatic check_spread(int s);
    real e[4], chi;
    int n = quart.sum();
    if (s == 3) e = '{n / 8.0, n / 8.0, n * 3 / 8.0, n * 3 / 8.0};
    else e = '{n / 4.0, n / 4.0, n / 4.0, n / 4.0};
    chi = 0;
    for (int k = 0; k < 4; ++k) chi += (quart[k] - e[k]) * (quart[k] - e[k]) / e[k];
    if (chi > 30.7) begin
      $write("%%Error: sel=%0d quarters %p chi=%f\n", s, quart, chi);
      `stop;
    end
    quart = '{0, 0, 0, 0};
  endtask

  initial begin
    obj = new;
    // The selector's own dist switched off
    obj.c_sel.constraint_mode(0);
    // Selector switched off by rand_mode(0), at each value in turn: it keeps its value
    obj.sel.rand_mode(0);
    for (int s = 1; s <= 3; ++s) begin
      obj.sel = s;
      for (int n = 0; n < N; ++n) begin
        if (obj.randomize() != 1) `stop;
        if (obj.sel != s) `stop;
        check_elems();
      end
      check_spread(s);
    end
    // Selector fixed by an inline constraint
    obj.sel.rand_mode(1);
    for (int s = 1; s <= 3; ++s) begin
      for (int n = 0; n < N; ++n) begin
        if (obj.randomize() with {sel == s;} != 1) `stop;
        if (obj.sel != s) `stop;
        check_elems();
      end
      check_spread(s);
    end
    // Selector random again, its dist still off: legal results
    for (int n = 0; n < N; ++n) begin
      if (obj.randomize() != 1) `stop;
      if (!(obj.sel inside {1, 2, 3})) `stop;
      check_elems();
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
