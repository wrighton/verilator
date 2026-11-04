// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Array elements selected in constraints and randomize() arguments
class Cls;
  rand logic [6:0] a[3];
  rand int i;
  constraint c {
    i == 5;
    a[1] == 7;
    a[i] == 0;
  }
endclass

class Nested;
  rand int unsigned a[3];
  rand int unsigned i;
  constraint c {
    i == 1;
    a[0] == 0;
    a[1] == 1;
    a[2] == 2;
    a[a[a[a[i]]]] == 1;
  }
endclass

// A signed index into an array with a negative bound
class Signed;
  rand int a[-2:5];
  bit signed [2:0] i = -1;
  constraint c {
    a[i] == 7;
    foreach (a[k]) a[k] inside {[0 : 6]} || k == int'(i);
  }
endclass

// A narrower signed index in range; the element the constraint selects is not checked, as
// it currently is not a[-1]
class SignedNarrow;
  rand int a[-2:5];
  bit signed [1:0] i = -1;
  constraint c {
    a[i] == 7;
    foreach (a[k]) a[k] inside {[0 : 6]} || a[k] == 7;
  }
endclass

// A method first widthed for a constraint reads as when called from procedural code
class ConstraintCalls;
  rand int x;
  int arr[4] = '{20, 21, 22, 23};
  constraint c {x == pick(9);}
  function int pick(int k);
    return arr[k];
  endfunction
endclass

module t;
  int a[4] = '{10, 11, 12, 13};
  int i;
  // A function first widthed for a 'with' clause reads as when called from procedural code
  function automatic int readA(int k);
    return a[k];
  endfunction
  initial begin
    Cls c;
    Nested n;
    Signed s;
    int ok;
    c = new;
    ok = c.randomize();
    `checkd(ok, 0);
    n = new;
    ok = n.randomize();
    `checkd(ok, 1);
    s = new;
    ok = s.randomize();
    `checkd(ok, 1);
    `checkd(s.a[-1], 7);
    begin
      SignedNarrow sn;
      sn = new;
      ok = sn.randomize();
      `checkd(ok, 1);
    end
    begin
      ConstraintCalls cc;
      int q[$];
      cc = new;
      q = a.find_index with (item == readA(9));
      `checkd(readA(9), 0);
      q = a.find_index with (item == readLate(9));
      `checkd(readLate(9), 0);
      `checkd(cc.pick(9), 0);
    end
    // Selects after a std::randomize() call read the whole index again
    begin
      int x;
      ok = std::randomize(x) with {x < 5;};
      `checkd(ok, 1);
      i = 9;
      `checkd(a[i], 0);
    end
    // In a locator method's 'with' clause, an out-of-range narrower signed index selects as its
    // unsigned value does, current behavior
    begin
      bit signed [1:0] si;
      int q[$];
      int qc[$];
      si = -1;
      q = a.find_index with (item == a[si]);
      qc = a.find_index with (item == a[$unsigned(si)]);
      `checkd(q == qc, 1);
    end
`ifdef VERILATOR
    // Elements as std::randomize() arguments, an extension
    i = 1;
    ok = std::randomize(a[i]) with {a[i] == 23;};
    `checkd(ok, 1);
    `checkd(a[1], 23);
    ok = std::randomize(a[32'd1]) with {a[32'sd1] == 24;};
    `checkd(ok, 1);
    `checkd(a[1], 24);
    // A function first widthed in a std::randomize() argument reads as when called procedurally
    begin
      int b[4];
      ok = std::randomize(b[pickLate(9)]);
      `checkd(ok, 1);
      `checkd(pickLate(9), 0);
    end
    // So it does as a std::randomize() argument
    begin
      bit signed [1:0] si;
      int b[4];
      int prior[4];
      si = -1;
      prior = a;
      b = a;
      ok = std::randomize(a[si]) with {a[si] == 25;};
      `checkd(ok, 1);
      ok = std::randomize(b[$unsigned(si)]) with {b[$unsigned(si)] == 25;};
      `checkd(ok, 1);
      foreach (a[k]) `checkd(a[k] != prior[k], b[k] != prior[k]);
    end
`endif
    $write("*-* All Finished *-*\n");
    $finish;
  end

  // Declared after their first use, so first widthed for a 'with' clause or a randomize() argument
  function automatic int readLate(int k);
    return a[k];
  endfunction
  function automatic int pickLate(int k);
    return a[k];
  endfunction
endmodule
