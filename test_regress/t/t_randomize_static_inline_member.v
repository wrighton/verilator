// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Inline constraints on static rand members of the class of a rand member object, which the
// object randomized reaches, so the solution is written to them, and on a static rand member of a
// class it does not reach, a state value

class Other;
  static rand bit [3:0] s;
endclass

class Member;
  static rand bit [7:0] q[$];
  static rand bit [3:0] t;
  rand bit [3:0] v;
endclass

class Holder;
  rand Member m;
  rand bit [3:0] w;
  function new;
    m = new;
  endfunction
endclass

module t;
  initial begin
    automatic Holder h = new;
    int randomize_result;

    // The size and the elements of a static queue
    repeat (8) begin
      Member::q.delete();
      randomize_result = h.randomize() with {
        m.q.size() == 3;
        foreach (m.q[i]) m.q[i] < 8'd10;
      };
      `checkd(randomize_result, 1);
      `checkd(Member::q.size(), 3);
      foreach (Member::q[i]) `checkd(Member::q[i] < 10, 1);
    end

    // Its size only
    repeat (8) begin
      Member::q = '{8'd1};
      randomize_result = h.randomize() with {m.q.size() == 2;};
      `checkd(randomize_result, 1);
      `checkd(Member::q.size(), 2);
    end

    // A static scalar
    repeat (8) begin
      Member::t = 4'd15;
      randomize_result = h.randomize() with {m.t < 4'd3;};
      `checkd(randomize_result, 1);
      `checkd(Member::t < 3, 1);
    end

    // A static of a class the object does not reach
    repeat (8) begin
      Other::s = 4'd7;
      randomize_result = h.randomize() with {w == Other::s;};
      `checkd(randomize_result, 1);
      `checkd(h.w, 7);
      `checkd(Other::s, 7);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
