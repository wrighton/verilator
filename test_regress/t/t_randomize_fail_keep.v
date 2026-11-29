// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A failed randomize() leaves the variables as they were (IEEE 1800-2023 18.6.3): those its
// solves set, and those set without the solver

// Unconstrained x is set without the solver
class Simple;
  rand bit [7:0] x;
  rand bit [7:0] y;
  constraint c {
    y > 10;
    y < 5;
  }
endclass

// The solve of the size of q sets z, then the elements cannot be solved
class SizePhase;
  rand bit [7:0] x;
  rand bit [7:0] z;
  rand bit [7:0] q[$];
  constraint c {
    q.size() == 2;
    foreach (q[i]) q[i] == z;
    z > 10;
    q[0] < 5;
  }
endclass

// Arrays and scalars, the sizes solved before the elements of d, which start empty
class Mixed;
  rand bit [7:0] x;
  rand int w;
  rand int d[];
  rand int q[$];
  constraint c {
    d.size() == 2;
    foreach (d[i]) d[i] inside {[1 : 3]};
    q.size() == d[0] + d[1];
    w == d.size();
  }
endclass

class Sized;
  rand bit [7:0] x;
  rand bit [7:0] z;
  rand bit [7:0] q[$];
  constraint c {
    q.size() == 2;
    foreach (q[i]) q[i] == z;
    z < 8'd100;
  }
endclass

// A rand handle compared with null in a global constraint
class Item;
  rand int v;
  constraint c_v {v inside {[1 : 5]};}
endclass

class Guarded;
  rand Item h;
  rand int x;
  constraint c_x {if (h != null) x == h.v;}
endclass

class Inline;
  rand bit [7:0] x;
  rand bit [7:0] y;
  rand bit [7:0] q[$];
endclass

module t;
  initial begin
    automatic Simple simple = new;
    automatic SizePhase sizePhase = new;
    automatic Mixed mixed = new;
    automatic Inline inl = new;
    automatic Sized sized = new;
    automatic Guarded guarded = new;
    int ok;
    int changed;

    simple.x = 8'h5a;
    simple.y = 8'h33;
    ok = simple.randomize();
    `checkd(ok, 0);
    `checkd(simple.x, 8'h5a);
    `checkd(simple.y, 8'h33);

    sizePhase.x = 8'h5a;
    sizePhase.z = 8'h33;
    sizePhase.q = '{1};
    ok = sizePhase.randomize();
    `checkd(ok, 0);
    `checkd(sizePhase.x, 8'h5a);
    `checkd(sizePhase.z, 8'h33);
    `checkd(sizePhase.q.size(), 1);
    `checkd(sizePhase.q[0], 1);

    mixed.x = 8'h5a;
    mixed.w = 33;
    mixed.q = '{4};
    ok = mixed.randomize();
    `checkd(ok, 0);
    `checkd(mixed.x, 8'h5a);
    `checkd(mixed.w, 33);
    `checkd(mixed.d.size(), 0);
    `checkd(mixed.q.size(), 1);
    `checkd(mixed.q[0], 4);

    // Without and with a size solved
    inl.x = 8'h5a;
    inl.y = 8'h33;
    ok = inl.randomize() with {
      y > 10;
      y < 5;
    };
    `checkd(ok, 0);
    `checkd(inl.x, 8'h5a);
    `checkd(inl.y, 8'h33);
    inl.q = '{1};
    ok = inl.randomize() with {
      q.size() == 2;
      foreach (q[i]) q[i] == y;
      y > 10;
      q[0] < 5;
    };
    `checkd(ok, 0);
    `checkd(inl.x, 8'h5a);
    `checkd(inl.y, 8'h33);
    `checkd(inl.q.size(), 1);
    `checkd(inl.q[0], 1);

    // A call that succeeds sets the variables, those set without the solver too
    simple.c.constraint_mode(0);
    changed = 0;
    repeat (20) begin
      simple.x = 8'h5a;
      ok = simple.randomize() with {
        y inside {[1 : 3]};
      };
      `checkd(ok, 1);
      `checkd(simple.y inside {[1 : 3]}, 1);
      changed += simple.x != 8'h5a;
    end
    `checkd(changed > 15, 1);
    changed = 0;
    repeat (20) begin
      sized.x = 8'h5a;
      ok = sized.randomize();
      `checkd(ok, 1);
      `checkd(sized.q.size(), 2);
      `checkd(sized.q[1], sized.z);
      changed += sized.x != 8'h5a;
    end
    `checkd(changed > 15, 1);
    changed = 0;
    repeat (20) begin
      inl.x = 8'h5a;
      ok = inl.randomize() with {
        q.size() == 3;
        foreach (q[i]) q[i] == y;
        y < 8'd100;
      };
      `checkd(ok, 1);
      `checkd(inl.q.size(), 3);
      `checkd(inl.q[2], inl.y);
      changed += inl.x != 8'h5a;
    end
    `checkd(changed > 15, 1);

    // Either solved or, failed, left as it was
    guarded.h = new;
    guarded.x = 99;
    ok = guarded.randomize();
    if (ok != 0) begin
      `checkd(guarded.x, guarded.h.v);
    end
    else begin
      `checkd(guarded.x, 99);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
