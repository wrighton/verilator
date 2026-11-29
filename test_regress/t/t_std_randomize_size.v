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

class Cls;
  int m[$];
  function int sizeMember(int n);
    return std::randomize(m) with {
      m.size() == n;
      foreach (m[i]) m[i] == i * 2;
    };
  endfunction
endclass

class Holder;
  int q[$];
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
    automatic Holder holder = new;
    int q[$];
    int d[];
    bit [3:0] b[$];
    int a[$];
    int n;
    int randomize_result;
    int big[$];
    int changed;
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

    // Unconstrained elements of a sized argument are random
    randomize_result = std::randomize(big) with {big.size() == 10000;};
    `checkd(randomize_result, 1);
    `checkd(big.size(), 10000);
    changed = 0;
    for (int i = 1; i < 64; ++i) changed += big[i] != big[i - 1];
    `checkd(changed > 50, 1);

    // A size over the limit of +verilator+rand+array+max fails, naming the argument
    q = '{1, 2};
    randomize_result = std::randomize(q) with {q.size() == 32'h0400_0000;};
    `checkd(randomize_result, 0);
    `checkd(q.size(), 2);

    // Likewise of a member, named with its handle, reported at the call
    holder.q = '{1};
    randomize_result = std::randomize(holder.q) with {holder.q.size() == 32'h0400_0000;};
    `checkd(randomize_result, 0);
    `checkd(holder.q.size(), 1);

    // A size read from the elements of an argument that starts empty is kept within it
    dd.delete();
    randomize_result = std::randomize(dd, q) with {
      dd.size() == 2;
      foreach (dd[i]) dd[i] inside {[1:3]};
      q.size() == dd[0] + dd[1];
    };
    `checkd(q.size() <= 6, 1);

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
