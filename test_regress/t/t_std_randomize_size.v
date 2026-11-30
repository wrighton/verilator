// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// std::randomize() with constraints on the sizes of queue and dynamic array arguments solves the
// sizes, resizes the arguments, then solves their elements (IEEE 1800-2023 18.12, 18.4)

typedef struct {
  rand bit [3:0] a;
  bit [3:0] b;
} unpacked_t;

class Cls;
  int m[$];
  function int sizeMember(int n);
    return std::randomize(m) with {
      m.size() == n;
      foreach (m[i]) m[i] == i * 2;
    };
  endfunction
endclass

module t;
  function automatic int sizeOutput(output int d[]);
    return std::randomize(d) with {
      d.size() inside {[1:3]};
      foreach (d[i]) d[i] > 100;
    };
  endfunction

  initial begin
    automatic Cls c = new;
    int q[$];
    int d[];
    bit [3:0] b[$];
    bit [2:0] u[$];
    int a[$];
    int n;
    int randomize_result;
    int sizes_seen;
    int big[$];
    int changed;
    unpacked_t us[$];
    int dd[];

    repeat (10) begin
      randomize_result = std::randomize(q) with {q.size() == 3;};
      `checkd(randomize_result, 1);
      `checkd(q.size(), 3);
      randomize_result = std::randomize(d) with {d.size() == 2;};
      `checkd(randomize_result, 1);
      `checkd(d.size(), 2);
      // Elements constrained after the resize
      randomize_result = std::randomize(b) with {
        b.size() inside {[2:4]};
        foreach (b[i]) b[i] > 4'd9;
      };
      `checkd(randomize_result, 1);
      `checkd(b.size() >= 2 && b.size() <= 4, 1);
      foreach (b[i]) `checkd(b[i] > 4'd9, 1);
      // A size equal to another argument
      randomize_result = std::randomize(q, n) with {
        q.size() == n;
        n inside {[2:5]};
        foreach (q[i]) q[i] == i;
      };
      `checkd(randomize_result, 1);
      `checkd(q.size(), n);
      foreach (q[i]) `checkd(q[i], i);
      // Two arguments, one sized by the other
      randomize_result = std::randomize(a, q) with {
        a.size() == 2;
        q.size() == a.size() + 1;
        foreach (q[i]) q[i] == a.size();
      };
      `checkd(randomize_result, 1);
      `checkd(a.size(), 2);
      `checkd(q.size(), 3);
      foreach (q[i]) `checkd(q[i], 2);
      // In a class method, of a member
      randomize_result = c.sizeMember(4);
      `checkd(randomize_result, 1);
      `checkd(c.m.size(), 4);
      foreach (c.m[i]) `checkd(c.m[i], i * 2);
      // In a function, of an output argument
      randomize_result = sizeOutput(d);
      `checkd(randomize_result, 1);
      `checkd(d.size() >= 1 && d.size() <= 3, 1);
      foreach (d[i]) `checkd(d[i] > 100, 1);
    end

    // A size the elements cannot be solved with is solved again
    sizes_seen = 0;
    repeat (100) begin
      randomize_result = std::randomize(u) with {
        u.size() inside {[1:8]};
        foreach (u[i]) u[i] < 3'd3;
        unique {u};
      };
      `checkd(randomize_result, 1);
      `checkd(u.size() >= 1 && u.size() <= 3, 1);
      foreach (u[i]) for (int j = i + 1; j < u.size(); ++j) `checkd(u[i] != u[j], 1);
      sizes_seen |= 1 << u.size();
    end
    `checkd(sizes_seen, 'b1110);

    // A size the unique elements bound: only sizes 1 and 2 are feasible
    repeat (10) begin
      randomize_result = std::randomize(u) with {
        u.size() inside {[1:1000]};
        foreach (u[i]) u[i] < 3'd2;
        unique {u};
      };
      `checkd(randomize_result, 1);
      `checkd(u.size() >= 1 && u.size() <= 2, 1);
    end

    // Unconstrained elements of a sized argument are random, as are the rand members of
    // unpacked structs, but not their other members
    randomize_result = std::randomize(big) with {big.size() == 10000;};
    `checkd(randomize_result, 1);
    `checkd(big.size(), 10000);
    changed = 0;
    for (int i = 1; i < 64; ++i) changed += big[i] != big[i - 1];
    `checkd(changed > 50, 1);
    changed = 0;
    repeat (10) begin
      randomize_result = std::randomize(us) with {us.size() == 3;};
      `checkd(randomize_result, 1);
      `checkd(us.size(), 3);
      foreach (us[i]) begin
        changed += us[i].a != 0;
        `checkd(us[i].b, 0);
      end
    end
    `checkd(changed > 15, 1);

    // A size depending on the elements of another argument, which start empty
    repeat (10) begin
      dd.delete();
      q.delete();
      randomize_result = std::randomize(dd, q) with {
        dd.size() == 2;
        foreach (dd[i]) dd[i] inside {[1:3]};
        q.size() == dd[0] + dd[1];
      };
      `checkd(randomize_result, 1);
      `checkd(dd.size(), 2);
      `checkd(q.size(), dd[0] + dd[1]);
    end

    // Infeasible sizes or elements leave the argument as it was
    q = '{9, 9, 9};
    randomize_result = std::randomize(q) with {
      q.size() == 2;
      q.size() == 3;
    };
    `checkd(randomize_result, 0);
    `checkd(q.size(), 3);
    `checkd(q[0], 9);
    q = '{1, 2};
    randomize_result = std::randomize(q) with {
      q.size() == 3;
      foreach (q[i]) q[i] > 5 && q[i] < 3;
    };
    `checkd(randomize_result, 0);
    `checkd(q.size(), 2);
    `checkd(q[1], 2);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
