// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Test dynamic array reduction methods (xor, sum, and, or, product)
// without 'with' clause in constraints.
// Each method is tested in a separate class to avoid conflicting constraints.

module t;

  class XorTest;
    rand bit [7:0] data[];
    rand bit [7:0] result;
    function new();
      data = new[4];
    endfunction
    constraint c_size {data.size() == 4;}
    constraint c_xor {result == data.xor();}
  endclass

  class SumTest;
    rand bit [7:0] data[];
    rand bit [7:0] result;
    function new();
      data = new[4];
    endfunction
    constraint c_size {data.size() == 4;}
    constraint c_sum {result == data.sum();}
  endclass

  class AndTest;
    rand bit [7:0] data[];
    rand bit [7:0] result;
    function new();
      data = new[4];
    endfunction
    constraint c_size {data.size() == 4;}
    constraint c_and {result == data.and();}
  endclass

  class OrTest;
    rand bit [7:0] data[];
    rand bit [7:0] result;
    function new();
      data = new[4];
    endfunction
    constraint c_size {data.size() == 4;}
    constraint c_or {result == data.or();}
  endclass

  class ProductTest;
    rand bit [7:0] data[];
    rand bit [7:0] result;
    function new();
      data = new[4];
    endfunction
    constraint c_size {data.size() == 4;}
    constraint c_prod {result == data.product();}
  endclass

  // A 'with' clause reading a shorter array, whose elements out of range read as zero,
  // of a solved size and of a fixed one
  class ShortSolvedTest;
    rand bit [3:0] a[8];
    rand bit [3:0] d[];
    constraint c_size {d.size() inside {[3 : 6]};}
    constraint c_elem {foreach (d[i]) d[i] < 8;}
    constraint c_sum {a.sum() with (int'(d[item.index])) == 20;}
  endclass

  class ShortFixedTest;
    rand bit [3:0] a[8];
    rand bit [3:0] d[];
    rand bit [7:0] q[$];
    function new();
      d = new[5];
      q = '{0, 0, 0};
    endfunction
    constraint c_elem {foreach (d[i]) d[i] < 8;}
    constraint c_sum {
      a.sum() with (int'(d[item.index])) == 20;
      a.sum() with (int'(q[item.index])) == 300;
      d[6] == 0;
    }
  endclass

  // A random index out of range reads zero too, so is constrained into range here
  class RandIndexTest;
    rand bit [3:0] d[];
    rand int i;
    function new();
      d = new[5];
    endfunction
    constraint c {
      i inside {[0 : 9]};
      d[i] == 3;
    }
  endclass

  // Indices of other widths and indices read out of range themselves
  class IndexFormsTest;
    rand bit [7:0] d[];
    rand int e[];
    int bad = -1;
    rand bit signed [6:0] narrow;
    rand bit [32:0] wide_out;
    rand bit [32:0] wide_in;
    bit [64:0] wider = 65'h1_0000_0000_0000_0000;
    function new();
      d = new[2];
      e = new[1];
    endfunction
    constraint c {
      d[0] == 3;
      d[1] == 5;
      d[e[bad]] == 3;
      narrow inside {[-2 : 1]};
      d[narrow] == 0;
      wide_out == 33'h1_0000_0001;
      d[wide_out] == 0;
      wide_in inside {[0 : 1]};
      d[wide_in] == 5;
      d[wider] == 0;
    }
  endclass

  // A one-bit element as the whole constraint, and in the arm of a conditional not taken
  class BareTest;
    rand bit b[];
    rand bit x;
    int k = 1;
    bit take_first = 1;
    function new();
      b = new[2];
    endfunction
    constraint c {
      b[k];
      x == (take_first ? b[k] : b[k + 1]);
    }
  endclass

  // Elements selected by elements, each read once by the solver
  class NestedIndexTest;
    rand int n[];
    rand int i;
    rand int x;
    function new();
      n = new[1];
    endfunction
    constraint c {
      n[0] == 0;
      i == 0;
      x == n[n[n[n[n[n[n[n[n[n[n[n[n[n[n[n[n[n[n[n[i]]]]]]]]]]]]]]]]]]]];
    }
  endclass

  // An element of an array whose randomization is off
  class FrozenTest;
    rand bit [7:0] d[];
    rand bit [7:0] x;
    constraint c {
      d.size() == 1;
      x == d[0];
    }
  endclass

  initial begin
    static XorTest t_xor = new();
    static SumTest t_sum = new();
    static AndTest t_and = new();
    static OrTest t_or = new();
    static ProductTest t_prod = new();
    static ShortSolvedTest t_short_solved = new();
    static ShortFixedTest t_short_fixed = new();
    static RandIndexTest t_rand_index = new();
    static IndexFormsTest t_index_forms = new();
    static BareTest t_bare = new();
    static FrozenTest t_frozen = new();
    static NestedIndexTest t_nested_index = new();
    int randomize_result;

    repeat (10) begin
      bit [7:0] exp;
      int i;

      // Test xor
      randomize_result = t_xor.randomize();
      `checkd(randomize_result, 1);
      exp = 0;
      foreach (t_xor.data[i]) exp ^= t_xor.data[i];
      `checkh(t_xor.result, exp)

      // Test sum
      randomize_result = t_sum.randomize();
      `checkd(randomize_result, 1);
      exp = 0;
      foreach (t_sum.data[i]) exp += t_sum.data[i];
      `checkh(t_sum.result, exp)

      // Test and
      randomize_result = t_and.randomize();
      `checkd(randomize_result, 1);
      exp = 8'hff;
      foreach (t_and.data[i]) exp &= t_and.data[i];
      `checkh(t_and.result, exp)

      // Test or
      randomize_result = t_or.randomize();
      `checkd(randomize_result, 1);
      exp = 0;
      foreach (t_or.data[i]) exp |= t_or.data[i];
      `checkh(t_or.result, exp)

      // Test product
      randomize_result = t_prod.randomize();
      `checkd(randomize_result, 1);
      exp = 8'd1;
      foreach (t_prod.data[i]) exp *= t_prod.data[i];
      `checkh(t_prod.result, exp)

      // Test a shorter array in 'with'
      begin
        int sum;
        randomize_result = t_short_solved.randomize();
        `checkd(randomize_result, 1);
        sum = 0;
        foreach (t_short_solved.d[i]) sum += int'(t_short_solved.d[i]);
        `checkd(sum, 20);
        randomize_result = t_short_fixed.randomize();
        `checkd(randomize_result, 1);
        `checkd(t_short_fixed.d.size(), 5);
        sum = 0;
        foreach (t_short_fixed.d[i]) sum += int'(t_short_fixed.d[i]);
        `checkd(sum, 20);
        sum = 0;
        foreach (t_short_fixed.q[i]) sum += int'(t_short_fixed.q[i]);
        `checkd(sum, 300);
        randomize_result = t_rand_index.randomize();
        `checkd(randomize_result, 1);
        `checkd(t_rand_index.i < 5, 1'b1);
        `checkd(t_rand_index.d[t_rand_index.i], 3);
        randomize_result = t_index_forms.randomize();
        `checkd(randomize_result, 1);
        `checkd(t_index_forms.narrow < 0, 1'b1);
        `checkd(t_index_forms.wide_in, 1);
        randomize_result = t_bare.randomize();
        `checkd(randomize_result, 1);
        `checkd(t_bare.b[1], 1'b1);
        `checkd(t_bare.x, 1'b1);
        t_bare.k = -1;
        randomize_result = t_bare.randomize();
        `checkd(randomize_result, 0);
        t_bare.k = 1;
        randomize_result = t_nested_index.randomize();
        `checkd(randomize_result, 1);
        `checkd(t_nested_index.x, 0);
        t_frozen.d = new[1];
        t_frozen.d[0] = 8'(sum);
        t_frozen.d.rand_mode(0);
        randomize_result = t_frozen.randomize();
        `checkd(randomize_result, 1);
        `checkd(t_frozen.x, 8'(sum));
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
