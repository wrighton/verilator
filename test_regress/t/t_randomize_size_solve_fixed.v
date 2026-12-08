// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Array sizes fixed by the hard constraints in force keep their values while the other
// variables still take varied random values. A size the constraints let vary, also beside a
// fixed one, takes varied values, with its distribution shaped by the variables it depends on.

typedef struct {
  rand bit [6:0] x;
  rand bit [6:0] y;
} point_t;

// A struct array of a fixed size, checked for fresh and reused objects
class Points;
  rand point_t v[];
  constraint c {
    v.size() == 3;
    v[0].x < v[1].x;
    foreach (v[i]) v[i].y != 0;
  }
endclass

// A scalar queue whose size bounds meet at one value, and a dist on a variable tied to an element
class QueueScalars;
  rand bit [30:0] q[$];
  rand bit [30:0] payload;
  constraint c {
    q.size() >= 3;
    q.size() <= 3;
    foreach (q[i]) q[i] < 31'd16;
    payload == q[0] + 31'd1;
    payload dist {[31'd1:31'd2] :/ 1, [31'd3:31'd16] :/ 1};
  }
endclass

// A size ordered after a variable (see t_constraint_solve_before_size_kept for the order), and
// the same size fixed by a constraint turned on later, with the variable still varied
class OrderedSize;
  rand bit [31:0] x;
  rand bit ordered[];
  constraint variable_size {ordered.size() == int'(x[3:0]);}
  constraint fixed_size {ordered.size() == 3;}
  constraint c {
    x[31:4] == 0;
    x[3:0] < 10;
    soft x < 10;
  }
  constraint o {solve x before ordered.size();}
  constraint elems {foreach (ordered[i]) ordered[i] == 1;}
endclass

// One fixed size beside one that varies
class Mixed;
  rand bit mixed_fixed[];
  rand bit mixed_free[];
  constraint c {
    mixed_fixed.size() == 3;
    mixed_free.size() inside {[1 : 8]};
    foreach (mixed_fixed[i]) mixed_fixed[i] == 1;
    foreach (mixed_free[i]) mixed_free[i] == 1;
  }
endclass

// A fixed size that is turned off
class Toggled;
  rand bit toggled[];
  constraint fixed_size {toggled.size() == 3;}
  constraint range_size {toggled.size() inside {[0 : 9]};}
  constraint elems {foreach (toggled[i]) toggled[i] == 1;}
endclass

// A state condition choosing between a fixed and a free size
class Picked;
  bit pick_fixed;
  rand bit picked[];
  constraint pick {
    if (pick_fixed) picked.size() == 2;
    else picked.size() inside {[0 : 7]};
  }
  constraint elems {foreach (picked[i]) picked[i] == 1;}
endclass

typedef struct {rand bit [4:0] x;} selector_t;

// A size one random member value selects, which a uniform choice of the size would not keep rare
class MemberSized;
  rand selector_t members[];
  rand bit member_sized[];
  function new();
    members = new[1];
  endfunction
  constraint c {
    member_sized.size() == int'(members[0].x == 0);
    soft member_sized.size() < 4;
    foreach (member_sized[i]) member_sized[i] == 1;
  }
endclass

module t;
  initial begin
    begin
      automatic OrderedSize s = new;
      automatic int seen[int];
      automatic int ok;
      s.srandom(24);
      s.fixed_size.constraint_mode(0);
      repeat (200) begin
        ok = s.randomize();
        `checkd(ok, 1);
        `checkd(s.ordered.size(), int'(s.x));
        foreach (s.ordered[i]) `checkd(s.ordered[i], 1'b1);
        seen[s.ordered.size()] = 1;
      end
      `checkd(seen.num(), 10);
      seen.delete();
      s.variable_size.constraint_mode(0);
      s.fixed_size.constraint_mode(1);
      repeat (200) begin
        ok = s.randomize();
        `checkd(ok, 1);
        `checkd(s.ordered.size(), 3);
        foreach (s.ordered[i]) `checkd(s.ordered[i], 1'b1);
        seen[int'(s.x)] = 1;
      end
      `checkd(seen.num(), 10);
    end
    begin
      automatic Points reused = new;
      automatic int fresh_seen[int];
      automatic int reused_seen[int];
      automatic int ok;
      repeat (16) begin
        automatic Points fresh = new;
        ok = fresh.randomize();
        `checkd(ok, 1);
        ok = reused.randomize();
        `checkd(ok, 1);
        `checkd(fresh.v.size(), 3);
        `checkd(reused.v.size(), 3);
        `checkd(fresh.v[0].x < fresh.v[1].x, 1'b1);
        `checkd(reused.v[0].x < reused.v[1].x, 1'b1);
        foreach (fresh.v[i]) `checkd(fresh.v[i].y != 0 && reused.v[i].y != 0, 1'b1);
        fresh_seen[fresh.v[2].y] = 1;
        reused_seen[reused.v[2].y] = 1;
      end
      `checkd(fresh_seen.num() >= 3, 1'b1);
      `checkd(reused_seen.num() >= 3, 1'b1);
    end
    begin
      automatic QueueScalars s = new;
      automatic int low = 0;
      automatic int ok;
      s.srandom(7);
      repeat (64) begin
        ok = s.randomize();
        `checkd(ok, 1);
        `checkd(s.q.size(), 3);
        `checkd(s.payload, s.q[0] + 31'd1);
        foreach (s.q[i]) `checkd(s.q[i] < 31'd16, 1'b1);
        if (s.payload <= 31'd2) ++low;
      end
      // Each dist range takes half the draws, though the low one has 2 of 16 values
      `checkd(low >= 20 && low <= 48, 1'b1);
    end
    begin
      automatic Mixed s = new;
      automatic int seen[int];
      automatic int ok;
      s.srandom(5);
      repeat (64) begin
        ok = s.randomize();
        `checkd(ok, 1);
        `checkd(s.mixed_fixed.size(), 3);
        `checkd(s.mixed_free.size() >= 1 && s.mixed_free.size() <= 8, 1'b1);
        foreach (s.mixed_fixed[i]) `checkd(s.mixed_fixed[i], 1'b1);
        foreach (s.mixed_free[i]) `checkd(s.mixed_free[i], 1'b1);
        seen[s.mixed_free.size()] = 1;
      end
      `checkd(seen.num() >= 6, 1'b1);
    end
    begin
      automatic Toggled s = new;
      automatic int seen[int];
      automatic int ok;
      s.srandom(11);
      s.fixed_size.constraint_mode(0);
      repeat (64) begin
        ok = s.randomize();
        `checkd(ok, 1);
        `checkd(s.toggled.size() <= 9, 1'b1);
        foreach (s.toggled[i]) `checkd(s.toggled[i], 1'b1);
        seen[s.toggled.size()] = 1;
      end
      `checkd(seen.num() >= 7, 1'b1);
      s.fixed_size.constraint_mode(1);
      repeat (16) begin
        ok = s.randomize();
        `checkd(ok, 1);
        `checkd(s.toggled.size(), 3);
        foreach (s.toggled[i]) `checkd(s.toggled[i], 1'b1);
      end
    end
    begin
      automatic Picked s = new;
      automatic int seen[int];
      automatic int ok;
      s.srandom(13);
      s.pick_fixed = 0;
      repeat (64) begin
        ok = s.randomize();
        `checkd(ok, 1);
        `checkd(s.picked.size() <= 7, 1'b1);
        foreach (s.picked[i]) `checkd(s.picked[i], 1'b1);
        seen[s.picked.size()] = 1;
      end
      `checkd(seen.num() >= 6, 1'b1);
      s.pick_fixed = 1;
      repeat (16) begin
        ok = s.randomize();
        `checkd(ok, 1);
        `checkd(s.picked.size(), 2);
        foreach (s.picked[i]) `checkd(s.picked[i], 1'b1);
      end
    end
    begin
      automatic MemberSized reused = new;
      for (int fresh = 0; fresh < 2; ++fresh) begin
        automatic int one_count = 0;
        repeat (512) begin
          automatic MemberSized s = reused;
          automatic int ok;
          if (fresh != 0) s = new;
          ok = s.randomize();
          `checkd(ok, 1);
          `checkd(s.member_sized.size(), int'(s.members[0].x == 0));
          one_count += s.member_sized.size();
        end
        // Size one has one matching member value, not half the solution space.
        `checkd(one_count > 0 && one_count < 64, 1'b1);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
