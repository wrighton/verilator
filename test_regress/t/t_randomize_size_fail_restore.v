// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A randomize() whose sizes are solved, but whose elements cannot be solved with them, fails
// leaving the arrays it resized as they were (IEEE 1800-2023 18.6.3). The sizes are solved
// before the elements of d, which start empty, so the size of q is not that of their sum.

class Chained;
  rand int d[];
  rand int q[$];
  constraint c {
    d.size() == 2;
    foreach (d[i]) d[i] inside {[1 : 3]};
    q.size() == d[0] + d[1];
  }
endclass

class Plain;
  rand int q[$];
endclass

class Inline;
  rand int d[];
  rand int q[$];
endclass

class Member;
  rand int d[];
  rand Plain p;
  constraint c {
    d.size() == 2;
    foreach (d[i]) d[i] inside {[1 : 3]};
    p.q.size() == d[0] + d[1];
  }
  function new;
    p = new;
  endfunction
endclass

module t;
  initial begin
    automatic Chained chained = new;
    automatic Inline inl = new;
    automatic Member member = new;
    int ok;

    chained.q = '{4};
    ok = chained.randomize();
    `checkd(ok, 0);
    `checkd(chained.d.size(), 0);
    `checkd(chained.q.size(), 1);
    `checkd(chained.q[0], 4);

    inl.q = '{4};
    ok = inl.randomize() with {
      d.size() == 2;
      foreach (d[i]) d[i] inside {[1 : 3]};
      q.size() == d[0] + d[1];
    };
    `checkd(ok, 0);
    `checkd(inl.d.size(), 0);
    `checkd(inl.q.size(), 1);
    `checkd(inl.q[0], 4);

    member.p.q = '{4};
    ok = member.randomize();
    `checkd(ok, 0);
    `checkd(member.d.size(), 0);
    `checkd(member.p.q.size(), 1);
    `checkd(member.p.q[0], 4);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
