// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Member objects skipped by a randomize() call, as null or with rand_mode(0), through each
// kind of handle, then a randomize() of another object by user code, which randomizes it and
// calls its callbacks as for any user call

class Leaf;
  rand bit [7:0] v;
  int pre;
  int posts;
  int post;
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++posts;
    ++post;
  endfunction
endclass

typedef struct {rand Leaf h;} holder_s;

typedef class CycB;

class CycA;
  rand CycB b;
  rand bit [7:0] v;
endclass

class CycB;
  rand CycA a;
  rand bit [7:0] v;
endclass

class Routes;
  rand Leaf scalar;
  rand Leaf arr[2];
  rand Leaf q[$];
  rand Leaf dyn[];
  rand holder_s st;
  rand CycA cyc;
  rand bit [7:0] x;
  function new;
    scalar = new;
    foreach (arr[i]) arr[i] = new;
    begin
      automatic Leaf t = new;
      q.push_back(t);
    end
    dyn = new[1];
    dyn[0] = new;
    st.h = new;
    cyc = new;
    cyc.b = new;
    cyc.b.a = cyc;
  endfunction
endclass

// randomize() of an object a non-rand handle holds, called by the pre_randomize() of an object
// holding no rand handles: each call randomizes the object's members and calls their callbacks
class HookBranch;
  rand Leaf child;
  function new;
    child = new;
  endfunction
endclass

class Hook;
  HookBranch branch;
  int oks;
  function new;
    branch = new;
  endfunction
  function void pre_randomize();
    repeat (4) oks += branch.randomize();
  endfunction
endclass

module t;
  initial begin
    automatic Routes r = new;
    automatic Leaf u = new;
    int res;
    r.scalar = null;
    r.arr[0] = null;
    r.q[0] = null;
    r.dyn[0] = null;
    r.st.h = null;
    r.cyc.b = null;
    res = r.randomize();
    `checkd(res, 1);
    res = u.randomize();
    `checkd(res, 1);
    `checkd(u.posts, 1);
    r.scalar = new;
    r.scalar.rand_mode(0);
    r.arr[0] = new;
    r.arr[0].rand_mode(0);
    r.st.h = new;  // Back for the struct route
    res = r.randomize();
    `checkd(res, 1);
    `checkd(r.scalar.posts, 0);
    res = u.randomize();
    `checkd(res, 1);
    `checkd(u.posts, 2);
    begin
      automatic Hook h = new;
      automatic Hook d = new;
      res = h.randomize();
      `checkd(res, 1);
      `checkd(h.oks, 4);
      `checkd(h.branch.child.pre, 4);
      `checkd(h.branch.child.post, 4);
      repeat (4) begin
        res = d.branch.randomize();
        `checkd(res, 1);
      end
      `checkd(d.branch.child.pre, 4);
      `checkd(d.branch.child.post, 4);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
