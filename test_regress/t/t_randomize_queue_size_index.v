// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An element select of an array indexed by the size of a rand queue or dynamic array reads
// the size the solve gives it, if a constraint constrains the size, as one reading an element
// of the array by its size does; else the size the array has, which it keeps

class Sized;
  rand bit [7:0] rq[$];
  rand bit [7:0] arr[4];
  constraint c_sz {rq.size() inside {[1 : 3]};}
  constraint c_idx {arr[rq.size()] == 8'd7;}
endclass

class Empty;
  rand bit [7:0] rd[];
  rand bit [7:0] arr[4];
  constraint c_idx {arr[rd.size()] == 8'd6;}
  constraint c_sz {rd.size() == 0;}
endclass

class Offset;
  rand bit [7:0] rq[$];
  rand bit [7:0] arr[2:5];
  constraint c_sz {rq.size() inside {[3 : 5]};}
  constraint c_idx {arr[rq.size()] == 8'd5;}
  constraint c_last {rq[rq.size() - 1] == 8'd9;}
endclass

// Sized by the read of its last element
class Unsized;
  rand bit [7:0] rq[$];
  rand bit [7:0] arr[4];
  constraint c_idx {arr[rq.size()] == 8'd7;}
  constraint c_last {rq[rq.size() - 1] == 8'd8;}
endclass

// Read only in the index of another array's select
class State;
  rand bit [7:0] rq[$];
  rand bit [7:0] arr[4];
  constraint c_idx {arr[rq.size()] == 8'd7;}
endclass

class Grid;
  rand bit [7:0] rq[$];
  rand bit [7:0] m[2][4];
  constraint c_idx {m[1][rq.size()] == 8'd6;}
endclass

// Of a member object's array
class Sub;
  rand bit [7:0] arr[4];
endclass

class Member;
  rand bit [7:0] rq[$];
  rand Sub sub;
  constraint c_idx {sub.arr[rq.size()] == 8'd3;}
  function new();
    sub = new;
  endfunction
endclass

// Sized by the read of an element before its last
class Before;
  rand bit [7:0] q[$];
  constraint c_k {q[q.size() - 2] == 8'd4;}
endclass

module t;
  initial begin
    automatic Sized s = new;
    automatic Empty e = new;
    automatic Offset o = new;
    automatic Unsized u = new;
    automatic State st = new;
    automatic Grid g = new;
    automatic Before b = new;
    automatic Member m = new;
    int randomize_result;
    int sizes[int];

    repeat (16) begin
      randomize_result = s.randomize();
      `checkd(randomize_result, 1);
      `checkd(s.rq.size() inside {[1 : 3]}, 1'b1);
      `checkd(s.arr[s.rq.size()], 7);
      sizes[s.rq.size()] = 1;
    end
    `checkd(sizes.num() > 1, 1'b1);

    randomize_result = e.randomize();
    `checkd(randomize_result, 1);
    `checkd(e.rd.size(), 0);
    `checkd(e.arr[0], 6);

    repeat (8) begin
      randomize_result = o.randomize();
      `checkd(randomize_result, 1);
      `checkd(o.rq.size() inside {[3 : 5]}, 1'b1);
      `checkd(o.arr[o.rq.size()], 5);
      `checkd(o.rq[o.rq.size() - 1], 9);
    end

    u.rq = '{1, 2};
    repeat (8) begin
      randomize_result = u.randomize();
      `checkd(randomize_result, 1);
      `checkd(u.rq.size() inside {[1 : 3]}, 1'b1);
      `checkd(u.rq[u.rq.size() - 1], 8);
      `checkd(u.arr[u.rq.size()], 7);
    end
    randomize_result = u.randomize() with {rq.size() == 3;};
    `checkd(randomize_result, 1);
    `checkd(u.rq.size(), 3);
    `checkd(u.arr[3], 7);
    `checkd(u.rq[2], 8);

    // Not constrained, so the size stays
    st.rq = '{1, 2};
    g.rq = '{1, 2};
    m.rq = '{1, 2};
    repeat (8) begin
      randomize_result = st.randomize();
      `checkd(randomize_result, 1);
      `checkd(st.rq.size(), 2);
      `checkd(st.arr[2], 7);
      randomize_result = g.randomize();
      `checkd(randomize_result, 1);
      `checkd(g.rq.size(), 2);
      `checkd(g.m[1][2], 6);
      randomize_result = m.randomize();
      `checkd(randomize_result, 1);
      `checkd(m.rq.size(), 2);
      `checkd(m.sub.arr[2], 3);
    end

    repeat (8) begin
      randomize_result = b.randomize();
      `checkd(randomize_result, 1);
      `checkd(b.q.size() >= 2, 1'b1);
      `checkd(b.q[b.q.size() - 2], 4);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
