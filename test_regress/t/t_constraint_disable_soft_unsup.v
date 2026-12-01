// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A disable soft discards the soft constraints the variable it names directly appears in
// (IEEE 1800-2023 18.5.13.2), which for the member of an object selected by a random index or
// of a queue element are not known apart from those of the other objects' members

class Elem;
  rand bit [7:0] x;
  int k;
  constraint c_own {soft x == 8'(k * 10 + 5);}
endclass

class Holder;
  rand Elem objs[3];
  rand bit [1:0] r;
  constraint c {
    soft objs[0].x == 8'd5;
    soft objs[1].x == 8'd15;
    soft objs[2].x == 8'd25;
  }
  function new;
    foreach (objs[i]) begin
      objs[i] = new;
      objs[i].k = i;
    end
  endfunction
endclass

class Owner;
  rand Elem objs[3];
  rand bit [1:0] r;
  function new;
    foreach (objs[i]) begin
      objs[i] = new;
      objs[i].k = i;
    end
  endfunction
endclass

class Queued;
  rand Elem dq[$];
  constraint c {
    soft dq[0].x < 10;
    soft dq[1].x < 10;
  }
  function new;
    Elem elem;
    repeat (2) begin
      elem = new;
      dq.push_back(elem);
    end
  endfunction
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic Owner o = new;
    automatic Queued q = new;
    int ok;
    // The holder's soft constraints on objs[0].x and objs[2].x
    ok = h.randomize() with {
      r == 1;
      disable soft objs[r].x;
    };
    // The soft constraint of objs[1]'s own class
    ok = o.randomize() with {
      r == 1;
      disable soft objs[r].x;
    };
    // The soft constraint on dq[1].x
    ok = q.randomize() with {disable soft dq[0].x;};
    $stop;
  end
endmodule
