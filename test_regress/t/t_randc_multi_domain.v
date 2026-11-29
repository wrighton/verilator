// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// randc variables and array elements cycling through domains of different lengths each restart
// their own cycle when its values are used up (IEEE 1800-2023 18.4.2)

// Cycles of 7, 2 and 5 values
class Domains;
  randc bit [2:0] a;
  randc bit [1:0] b;
  randc bit [3:0] c;
  constraint dom {
    a != 3'd7;
    b inside {[0 : 1]};
    c < 4'd5;
  }
endclass

class PhasedDomains extends Domains;
  rand bit [1:0] p;
  rand bit [1:0] q;
  constraint ph {
    solve p before q;
    q != p;
  }
endclass

// Elements cycling through 7, 4 and 8 values
class Span;
  randc bit [2:0] arr[3];
  constraint span {
    arr[0] != 3'd7;
    arr[1] < 3'd4;
  }
endclass

// Elements cycling through 7 and 8 values
class Tie;
  randc bit [2:0] arr[2];
  constraint tie {arr[0] != 3'd7;}
endclass

// Cycles the constraint couples, and one independent of them
class Coupled;
  randc bit a;
  randc bit b;
  randc bit c;
  randc bit [2:0] d;
  constraint k {
    {a, b, c} inside {3'b001, 3'b010, 3'b100};
    d != 3'd7;
  }
endclass

// Each window of a cycle's length draws no value twice
class CycleCheck;
  int len;
  int count;
  bit [15:0] seen;
  function new(int len);
    this.len = len;
  endfunction
  function void draw(int value);
    if (count % len == 0) seen = 0;
    `checkd(seen[value], 0);
    seen[value] = 1;
    ++count;
  endfunction
endclass

module t;
  initial begin
    int randomize_result;

    // Each cycle restarts when its own values are used up, also when another restarts at the
    // same solve
    begin
      automatic Domains d = new;
      automatic PhasedDomains pd = new;
      automatic CycleCheck checks[6];
      foreach (checks[i]) checks[i] = new(i % 3 == 0 ? 7 : i % 3 == 1 ? 2 : 5);
      repeat (70) begin
        randomize_result = d.randomize();
        `checkd(randomize_result, 1);
        randomize_result = pd.randomize();
        `checkd(randomize_result, 1);
        `checkd(pd.q != pd.p, 1);
        checks[0].draw(int'(d.a));
        checks[1].draw(int'(d.b));
        checks[2].draw(int'(d.c));
        checks[3].draw(int'(pd.a));
        checks[4].draw(int'(pd.b));
        checks[5].draw(int'(pd.c));
      end
    end

    // arr[0] and arr[1] exhaust at the same solve, every 28 calls
    begin
      automatic Span sp = new;
      automatic CycleCheck check0 = new(7);
      automatic CycleCheck check1 = new(4);
      automatic CycleCheck check2 = new(8);
      repeat (112) begin
        randomize_result = sp.randomize();
        `checkd(randomize_result, 1);
        check0.draw(int'(sp.arr[0]));
        check1.draw(int'(sp.arr[1]));
        check2.draw(int'(sp.arr[2]));
      end
    end

    // A cycle of 8 values that drew the same 7 values as an exhausted cycle of 7 goes on
    repeat (32) begin
      Tie ti;
      CycleCheck check0;
      CycleCheck check1;
      ti = new;
      check0 = new(7);
      check1 = new(8);
      repeat (16) begin
        randomize_result = ti.randomize();
        `checkd(randomize_result, 1);
        check0.draw(int'(ti.arr[0]));
        check1.draw(int'(ti.arr[1]));
      end
    end

    // The independent cycle goes on while the coupled ones restart as the constraint requires
    begin
      automatic Coupled cp = new;
      automatic CycleCheck check_d = new(7);
      repeat (42) begin
        randomize_result = cp.randomize();
        `checkd(randomize_result, 1);
        `checkd(cp.a + cp.b + cp.c, 1);
        check_d.draw(int'(cp.d));
      end
    end

    // A failing randomize(null) draws nothing: the cycles go on
    begin
      automatic Domains d = new;
      automatic CycleCheck check_a = new(7);
      automatic CycleCheck check_b = new(2);
      automatic CycleCheck check_c = new(5);
      bit [2:0] a;
      repeat (35) begin
        randomize_result = d.randomize();
        `checkd(randomize_result, 1);
        check_a.draw(int'(d.a));
        check_b.draw(int'(d.b));
        check_c.draw(int'(d.c));
        a = d.a;
        d.a = 3'd7;
        randomize_result = d.randomize(null);
        `checkd(randomize_result, 0);
        d.a = a;
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
