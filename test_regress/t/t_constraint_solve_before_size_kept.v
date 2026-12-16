// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// A variable ordered before a size is chosen once per call, by the solve of the sizes
class SizeAfter;
  rand bit [7:0] ordered;
  rand int unsigned len;
  rand bit [2:0] q[];
  constraint c_q {
    q.size() == len;
    len inside {[1 : 8]};
    foreach (q[i]) q[i] != 0;
  }
  constraint c_ordered {
    ordered < 2;
    ordered == 0 -> len == 1;
    solve ordered before len;
  }
endclass

// A variable ordered before a size takes a value only the constraints of the elements rule out
class Fallback;
  rand bit mode;
  rand int unsigned len;
  rand bit [2:0] q[];
  constraint c_q {
    q.size() == len;
    len inside {[4 : 6]};
    unique {q};
  }
  constraint c_mode {
    mode == 1 -> foreach (q[i]) q[i] < 2;
    solve mode before len;
  }
endclass

// Nor one a soft constraint on the elements rules out, satisfiable with the other value
class SoftKept;
  rand bit mode;
  rand int unsigned len;
  rand int q[];
  constraint c_q {
    q.size() == len;
    len inside {[1 : 8]};
    foreach (q[i]) q[i] inside {[0 : 7]};
  }
  constraint c_mode {solve mode before len;}
  constraint c_soft {soft (mode == 0 || q[0] == 8);}
endclass

// A variable ordered before a size, then an element, which only the final solve orders, with
// many soft constraints, all satisfiable
class ElemAfter;
  rand bit mode;
  rand int unsigned len;
  rand bit [2:0] q[];
  rand bit [2:0] z;
  rand bit [7:0] s[70];
  constraint c_q {
    q.size() == len;
    len inside {[1 : 8]};
    mode == 0 -> len == 1;
    solve mode before len;
  }
  constraint c_z {
    z != q[0];
    solve q[0] before z;
  }
  constraint c_s {foreach (s[i]) soft s[i] == 8'(i * 3);}
endclass

module t;
  initial begin
    automatic SizeAfter a = new;
    automatic Fallback f = new;
    automatic SoftKept k = new;
    automatic int ok;
    repeat (20) begin
      ok = a.randomize();
      `checkd(ok, 1);
      `checkd(a.q.size(), a.len);
      `checkd(a.ordered < 2, 1'b1);
      if (a.ordered == 0) `checkd(a.len, 1);
      foreach (a.q[i]) `checkd(a.q[i] != 0, 1'b1);
    end
    repeat (20) begin
      ok = f.randomize();
      `checkd(ok, 1);
      `checkd(f.q.size(), f.len);
      `checkd(f.mode, 1'b0);
    end
    repeat (40) begin
      ok = k.randomize();
      `checkd(ok, 1);
      `checkd(k.q.size(), k.len);
      `checkd(k.mode, 1'b0);
    end
    begin
      automatic ElemAfter e = new;
      automatic int zeros = 0;
      repeat (100) begin
        ok = e.randomize();
        `checkd(ok, 1);
        `checkd(e.q.size(), e.len);
        if (e.mode == 0) `checkd(e.len, 1);
        `checkd(e.z != e.q[0], 1'b1);
        foreach (e.s[i]) `checkd(e.s[i], 8'(i * 3));
        zeros += int'(e.mode == 0);
      end
      // mode is chosen first, each value half of the calls; of independent calls, this bound
      // holds but with probability below 1e-6
      `check_range(zeros, 25, 75);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
