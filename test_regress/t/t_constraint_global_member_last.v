// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

class Sub;
  rand bit [7:0] y;
endclass

class Pair;
  rand bit [7:0] v;
  rand Sub s;
  function new();
    s = new;
  endfunction
endclass

// The member of the last element of a queue is solved, and out of range of an empty queue, as
// the member of an element by an index is
class Tail;
  rand Pair q[$];
  constraint c_q {q[$].v == 8'd77;}
endclass

class TailHolder;
  rand Tail t;
  rand bit [7:0] k;
  constraint c_k {k == 1;}
  function new();
    t = new;
  endfunction
endclass

// Of elements counted back from the last, also members of their member objects
class Back;
  rand Pair q[$];
  int k = 2;
  constraint c_q {
    q[$].v == 8'd4;
    q[$ - 1].v == 8'd3;
    q[$ - k].v == 8'd2;
    q[0].v < 8'd3;
    q[$].s.y == 8'd5;
    q[$ - 1].s.y == 8'd6;
  }
  function new();
    Pair p;
    repeat (3) begin
      p = new;
      q.push_back(p);
    end
  endfunction
endclass

module t;
  TailHolder holder;
  Pair first;
  Pair last;
  int ok;
  initial begin
    holder = new;
    ok = holder.randomize();
    `checkh(ok, 0);
    first = new;
    last = new;
    last.v = 8'd77;
    last.v.rand_mode(0);
    holder.t.q.push_back(first);
    holder.t.q.push_back(last);
    ok = holder.randomize();
    `checkh(ok, 1);
    `checkh(holder.k, 8'd1);
    `checkh(last.v, 8'd77);
    begin
      automatic Back b = new;
      repeat (5) begin
        ok = b.randomize();
        `checkh(ok, 1);
        `checkh(b.q[2].v, 8'd4);
        `checkh(b.q[1].v, 8'd3);
        `checkh(b.q[0].v, 8'd2);
        `checkh(b.q[2].s.y, 8'd5);
        `checkh(b.q[1].s.y, 8'd6);
      end
      // One element: q[$ - 1] and q[$ - k] select none
      b.q = '{b.q[0]};
      ok = b.randomize();
      `checkh(ok, 0);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
