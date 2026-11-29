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
// randomize() never writes the state, and fails when the value is outside the set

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
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
