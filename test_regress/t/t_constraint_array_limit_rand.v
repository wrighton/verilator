// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// randomize() fails while a constraint reducing a random array over --constraint-array-limit is
// enabled, also under a guard it could make false, keeping the values; a state array is reduced as
// is

// verilator lint_off CONSTRAINTIGN
class Only;
  rand bit [6:0] data[33];
  rand int x;
  constraint c_sum {data.sum() with (int'(item)) < 1000;}
  constraint c_x {x inside {[1:5]};}
endclass

class Other;
  rand bit [6:0] data[33];
  constraint c_sum {data.sum() with (int'(item)) < 1000;}
  constraint c_el {foreach (data[i]) data[i] < 50;}
endclass

class Bounds;
  rand bit [6:0] up[3:35];
  rand bit [6:0] dn[35:3];
endclass

class Inner;
  rand bit [6:0] data[33];
endclass

class Member;
  rand Inner in;
  function new;
    in = new;
  endfunction
  constraint c_sum {in.data.sum() with (int'(item)) < 1000;}
endclass

class Guard;
  rand bit [6:0] data[33];
  rand int x;
  constraint c_x {
    if ((data.sum() with (int'(item))) > 5) x == 1;
    else x == 2;
  }
endclass

class Branch;
  rand bit [6:0] data[33];
  rand bit g;
  constraint c_g {if (g) (data.sum() with (int'(item))) < 1000;}
endclass

class Ignored;
  rand bit [6:0] data[33];
  rand int x;
  constraint c_pow {(data.sum() with (int'(item))) < 3 ** x;}
  constraint c_x {
    x > 4;
    x < 2;
  }
endclass

class Unsup;
  rand bit [6:0] data[33];
  rand int unsigned i;
  string names[4];
  constraint c_name {(data.sum() with (int'(item))) < 1000 || names[i] == "x";}
  constraint c_i {
    i > 4;
    i < 2;
  }
endclass

class Soft;
  rand bit [6:0] data[33];
  constraint c_sum {soft (data.sum() with (int'(item))) < 10;}
endclass

class State;
  int cfg[33];
  rand int x;
  constraint c_x {x == (cfg.sum() with (item));}
endclass

class Big;
  rand bit [7:0] data[65536];
  constraint c_sum {data.sum() with (int'(item)) < 100;}
endclass
// verilator lint_on CONSTRAINTIGN

module t;
  initial begin
    begin : only_case
      Only only;
      bit [6:0] data[33];
      int ok;
      only = new;
      foreach (only.data[i]) only.data[i] = 7'(i);
      only.x = 9;
      data = only.data;
      ok = only.randomize();
      `checkd(ok, 0);
      `checkd(only.data == data, 1);
      `checkd(only.x, 9);
      only.c_sum.constraint_mode(0);
      ok = only.randomize();
      `checkd(ok, 1);
      `checkd(only.x inside {[1 : 5]}, 1);
    end
    begin : other_case
      Other other;
      int ok;
      other = new;
      ok = other.randomize();
      `checkd(ok, 0);
    end
    begin : bounds_case
      Bounds bounds;
      int ok;
      bounds = new;
      // verilator lint_off CONSTRAINTIGN
      ok = bounds.randomize() with {(up.sum() with (int'(item))) < 1000;};
      `checkd(ok, 0);
      ok = bounds.randomize() with {(dn.sum() with (int'(item))) < 1000;};
      `checkd(ok, 0);
      // verilator lint_on CONSTRAINTIGN
    end
    begin : member_case
      Member member;
      int ok;
      member = new;
      ok = member.randomize();
      `checkd(ok, 0);
    end
    begin : guard_case
      Guard guard;
      int ok;
      guard = new;
      ok = guard.randomize();
      `checkd(ok, 0);
    end
    begin : branch_case
      Branch branch;
      int ok;
      branch = new;
      ok = branch.randomize();
      `checkd(ok, 0);
    end
    begin : ignored_case
      Ignored ignored;
      int ok;
      ignored = new;
      ok = ignored.randomize();
      `checkd(ok, 0);
    end
    begin : unsup_case
      Unsup unsup;
      int ok;
      unsup = new;
      ok = unsup.randomize();
      `checkd(ok, 0);
      unsup.c_name.constraint_mode(0);
      ok = unsup.randomize();
      `checkd(ok, 0);
    end
    begin : soft_case
      Soft soft_c;
      int ok;
      soft_c = new;
      ok = soft_c.randomize();
      `checkd(ok, 1);
    end
    begin : state_case
      State state;
      int ok;
      state = new;
      foreach (state.cfg[i]) state.cfg[i] = i;
      ok = state.randomize();
      `checkd(ok, 1);
      `checkd(state.x, 528);
    end
    begin : big_case
      Big big;
      int ok;
      big = new;
      repeat (4) begin
        ok = big.randomize();
        `checkd(ok, 0);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
