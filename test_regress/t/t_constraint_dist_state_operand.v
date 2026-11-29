// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A dist on a state expression is a membership test of its value (IEEE 1800-2023 18.5.3):
// randomize() never writes the state, and fails when the value is outside the set, unless the
// dist is soft (18.5.13), as is the set of a soft dist on a random variable

class Mixed;
  rand int unsigned d;
  int unsigned nf;
endclass

class Member;
  rand Mixed m;
  constraint c {
    m.nf dist {
      5 := 9,
      70 := 1
    };
  }
  function new();
    m = new;
  endfunction
endclass

class MemberRange;
  rand Mixed m;
  constraint c {
    m.nf dist {
      [1 : 10] := 1,
      [100 : 200] :/ 2
    };
  }
  function new();
    m = new;
  endfunction
endclass

class MemberExpr;
  rand Mixed m;
  constraint c {
    (m.nf + 1) dist {
      6 := 1,
      71 := 1
    };
  }
  function new();
    m = new;
  endfunction
endclass

class Own;
  rand bit [7:0] r;
  int unsigned s;
  constraint c {
    s dist {
      3 := 1,
      4 := 1
    };
    r < 8'd10;
  }
endclass

class SoftMember;
  rand Mixed m;
  constraint c {
    soft m.nf dist {
      5 := 9,
      [100 : 200] :/ 1
    };
  }
  function new();
    m = new;
  endfunction
endclass

class SoftRand;
  rand bit [6:0] x;
  constraint s {
    soft x dist {
      7'd14 := 1,
      7'd32 := 1
    };
  }
  constraint h {x == 7'd91;}
endclass

module t;
  int ok;
  initial begin
    automatic Member mb = new;
    automatic MemberRange mr = new;
    automatic MemberExpr me = new;
    automatic Own ow = new;
    repeat (32) begin
      mb.m.nf = 5;
      ok = mb.randomize();
      `checkd(ok, 1);
      `checkd(mb.m.nf, 5);
      mb.m.nf = 70;
      ok = mb.randomize();
      `checkd(ok, 1);
      `checkd(mb.m.nf, 70);
      mr.m.nf = 150;
      ok = mr.randomize();
      `checkd(ok, 1);
      `checkd(mr.m.nf, 150);
      mr.m.nf = 7;
      ok = mr.randomize();
      `checkd(ok, 1);
      `checkd(mr.m.nf, 7);
      me.m.nf = 5;
      ok = me.randomize();
      `checkd(ok, 1);
      `checkd(me.m.nf, 5);
      ow.s = 3;
      ok = ow.randomize();
      `checkd(ok, 1);
      `checkd(ow.s, 3);
      `checkd(ow.r < 10, 1'b1);
    end
    // Outside the set: randomize() fails and leaves the state
    mb.m.nf = 7;
    ok = mb.randomize();
    `checkd(ok, 0);
    `checkd(mb.m.nf, 7);
    mr.m.nf = 50;
    ok = mr.randomize();
    `checkd(ok, 0);
    `checkd(mr.m.nf, 50);
    ow.s = 5;
    ok = ow.randomize();
    `checkd(ok, 0);
    `checkd(ow.s, 5);
    // A soft dist is dropped when the value is outside its set
    begin
      automatic SoftMember sm = new;
      automatic SoftRand sr = new;
      repeat (8) begin
        sm.m.nf = 150;
        ok = sm.randomize();
        `checkd(ok, 1);
        `checkd(sm.m.nf, 150);
        sm.m.nf = 91;
        ok = sm.randomize();
        `checkd(ok, 1);
        `checkd(sm.m.nf, 91);
        ok = sr.randomize();
        `checkd(ok, 1);
        `checkd(sr.x, 7'd91);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
