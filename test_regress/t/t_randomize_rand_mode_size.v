// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// rand_mode(0) on a size-constrained array keeps its size and contents
// (IEEE 1800-2023 18.8)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Sized;
  rand bit [3:0] q[$];
  rand bit [3:0] d[];
  rand bit [2:0] x;
  constraint c_q { q.size() inside {[1:4]}; }
  constraint c_d { d.size() inside {[1:4]}; }
endclass

// p has an element constraint, so the sizes are solved in a separate phase
class Mixed;
  rand bit [3:0] p[$];
  rand bit [3:0] q[$];
  rand bit [2:0] x;
  constraint c_p { p.size() == 2; foreach (p[i]) p[i] != 0; }
  constraint c_q { q.size() inside {[1:4]}; }
endclass

// No constraint of the class sizes d
class Plain;
  rand bit [7:0] d[];
endclass

// The size of s is related to n, and e takes the separate size phase
class Rel;
  rand bit [3:0] e[$];
  rand bit [3:0] s[$];
  rand bit [2:0] n;
  constraint c {
    e.size() inside {[1:3]};
    foreach (e[i]) e[i] < 8;
    s.size() == int'(n) + 1;
  }
endclass

class Derived extends Sized;
  rand bit [2:0] y;
endclass

module t;
  initial begin
    automatic Sized s = new;
    automatic Mixed m = new;
    automatic Derived dv = new;
    automatic Rel r = new;
    automatic Plain p = new;
    automatic int randomize_result;

    s.q = '{1, 2};
    s.d = '{5, 6, 7};
    s.q.rand_mode(0);
    s.d.rand_mode(0);
    repeat (10) begin
      randomize_result = s.randomize();
      `checkd(randomize_result, 1);
      if (s.q != '{1, 2} || s.d != '{5, 6, 7}) `stop;
    end
    // A state array violating its size constraint fails the randomization
    s.q = '{1, 2, 3, 4, 5};
    randomize_result = s.randomize();
    `checkd(randomize_result, 0);
    randomize_result = s.randomize() with { x == 1; };
    `checkd(randomize_result, 0);
    if (s.q != '{1, 2, 3, 4, 5}) `stop;
    s.q.rand_mode(1);
    repeat (10) begin
      randomize_result = s.randomize();
      `checkd(randomize_result, 1);
      if (s.q.size() < 1 || s.q.size() > 4 || s.d != '{5, 6, 7}) `stop;
    end

    m.q = '{3, 4, 5};
    m.q.rand_mode(0);
    repeat (10) begin
      randomize_result = m.randomize();
      `checkd(randomize_result, 1);
      if (m.q != '{3, 4, 5} || m.p.size() != 2 || m.p[0] == 0 || m.p[1] == 0) `stop;
      randomize_result = m.randomize() with { x == 3; };
      `checkd(randomize_result, 1);
      if (m.q != '{3, 4, 5} || m.p.size() != 2) `stop;
      `checkd(m.x, 3);
    end

    dv.q = '{7};
    dv.q.rand_mode(0);
    repeat (10) begin
      randomize_result = dv.randomize();
      `checkd(randomize_result, 1);
      if (dv.q != '{7} || dv.d.size() < 1 || dv.d.size() > 4) `stop;
    end

    // An inline size constraint checks a state array, as a constraint on any state variable
    s.d.rand_mode(0);
    randomize_result = s.randomize() with { d.size() == 2; };
    `checkd(randomize_result, 0);
    `checkd(s.d.size(), 3);
    s.d.rand_mode(1);

    p.d = new[9];
    p.d.rand_mode(0);
    randomize_result = p.randomize() with { d.size() == 2; };
    `checkd(randomize_result, 0);
    `checkd(p.d.size(), 9);
    randomize_result = p.randomize() with { d.size() == 9; };
    `checkd(randomize_result, 1);
    `checkd(p.d.size(), 9);
    p.d.rand_mode(1);
    randomize_result = p.randomize() with { d.size() == 2; };
    `checkd(randomize_result, 1);
    `checkd(p.d.size(), 2);

    // The other variables are solved for the size the state array keeps, in both solves
    r.s = '{1, 2, 3};
    r.s.rand_mode(0);
    repeat (10) begin
      randomize_result = r.randomize();
      `checkd(randomize_result, 1);
      `checkd(r.s.size(), 3);
      `checkd(r.n, 2);
    end
    r.s.rand_mode(1);
    // As for an array not in the list of the variables to randomize
    r.s = '{4, 5, 6, 7};
    repeat (10) begin
      randomize_result = r.randomize(n);
      `checkd(randomize_result, 1);
      `checkd(r.s.size(), 4);
      `checkd(r.n, 3);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
