// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The constraints of objects reading a rand static member, one variable for all of them, are
// solved together with the object holding them, though no constraint of it reads them

class FixElem;
  static rand bit [7:0] u;
  rand bit [7:0] r;
  constraint c {r == u;}
endclass

class FixHolder;
  rand FixElem a[3];
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

class DynElem;
  static rand bit [7:0] u;
  rand bit [7:0] r;
  constraint c {r == u + 8'd1;}
endclass

class DynHolder;
  rand DynElem a[];
  function new;
    a = new[3];
    foreach (a[i]) a[i] = new;
  endfunction
endclass

class QueueElem;
  static rand bit [7:0] u;
  rand bit [7:0] r;
  constraint c {r == ~u;}
endclass

class QueueHolder;
  rand QueueElem q[$];
  function new;
    QueueElem e;
    repeat (3) begin
      e = new;
      q.push_back(e);
    end
  endfunction
endclass

class AssocElem;
  static rand bit [7:0] u;
  rand bit [7:0] r;
  constraint c {r == (u ^ 8'h5a);}
endclass

class AssocHolder;
  rand AssocElem m[int];
  function new;
    m[3] = new;
    m[-7] = new;
    m[40] = new;
  endfunction
endclass

// Of rand member objects
class MemberElem;
  static rand bit [7:0] u;
  rand bit [7:0] r;
  constraint c {r == u - 8'd3;}
endclass

class MemberHolder;
  rand MemberElem m;
  rand MemberElem n;
  function new;
    m = new;
    n = new;
  endfunction
endclass

// A rand static member of the class of a rand member object
class Shared;
  static rand bit [7:0] s;
endclass

class ForeignElem;
  rand Shared sh;
  rand bit [7:0] r;
  constraint c {r == Shared::s;}
  function new;
    sh = new;
  endfunction
endclass

class ForeignHolder;
  rand ForeignElem a[2];
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// Of an array of a member object, with a null element, and the callbacks of each object once
class NestElem;
  static rand bit [7:0] u;
  rand bit [7:0] r;
  int pre_calls;
  int post_calls;
  constraint c {r == u;}
  function void pre_randomize;
    ++pre_calls;
  endfunction
  function void post_randomize;
    ++post_calls;
  endfunction
endclass

class NestInner;
  rand NestElem a[3];
  function new;
    a[0] = new;
    a[2] = new;
  endfunction
endclass

class NestHolder;
  rand NestInner in;
  function new;
    in = new;
  endfunction
endclass

// Its rand_mode off: kept, and read by the constraints
class ModeElem;
  static rand bit [7:0] u;
  rand bit [7:0] r;
  constraint c {r == u;}
endclass

class ModeHolder;
  rand ModeElem a[2];
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// The callbacks of the objects the holder solves, whose own randomize() is not called
class CbElem;
  static rand bit [7:0] s;
  rand bit [7:0] v;
  int pre_calls;
  int post_calls;
  constraint c {v == s;}
  function void pre_randomize;
    ++pre_calls;
  endfunction
  function void post_randomize;
    ++post_calls;
  endfunction
endclass

// Of an object a constraint of the holder selects
class CbSelElem;
  rand bit [7:0] v;
  int pre_calls;
  int post_calls;
  function void pre_randomize;
    ++pre_calls;
  endfunction
  function void post_randomize;
    ++post_calls;
  endfunction
endclass

class CbHolder;
  rand CbElem a[2];
  rand CbSelElem b[2];
  constraint k {foreach (b[i]) b[i].v < 8'd60;}
  function new;
    foreach (a[i]) a[i] = new;
    foreach (b[i]) b[i] = new;
  endfunction
endclass

// Known limits, pinned until the objects' constraints are solved with these modes: where a
// constraint_mode() call anywhere names a constraint of the objects' class, each object solves
// its constraints by itself, so the static differs between them
class DeadModeElem;
  static rand bit [7:0] s;
  rand bit [7:0] v;
  constraint c {
    v == s;
    s < 8'd50;
  }
endclass

class DeadModeHolder;
  rand DeadModeElem a[3];
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

class OffModeElem;
  static rand bit [7:0] s;
  rand bit [7:0] v;
  constraint c {
    v == s;
    s < 8'd50;
  }
endclass

class OffModeHolder;
  rand OffModeElem a[3];
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// And the holder's solve does not keep a member of one object whose rand_mode is off
class RandModeElem;
  static rand bit [7:0] s;
  rand bit [7:0] v;
  constraint c {
    v == s;
    s < 8'd50;
  }
endclass

class RandModeHolder;
  rand RandModeElem a[3];
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

module t;
  initial begin
    // Of a fixed-size array
    begin
      automatic FixHolder h = new;
      int randomize_result;
      int changes;
      bit [7:0] last;
      last = FixElem::u;
      changes = 0;
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        foreach (h.a[i]) `checkd(h.a[i].r, FixElem::u);
        if (FixElem::u != last) ++changes;
        last = FixElem::u;
      end
      `checkd(changes > 2, 1);
    end

    // Of a dynamic array
    begin
      automatic DynHolder h = new;
      int randomize_result;
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        foreach (h.a[i]) `checkd(h.a[i].r, DynElem::u + 8'd1);
      end
    end

    // Of a queue
    begin
      automatic QueueHolder h = new;
      int randomize_result;
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        foreach (h.q[i]) `checkd(h.q[i].r, ~QueueElem::u);
      end
    end

    // Of an associative array
    begin
      automatic AssocHolder h = new;
      int randomize_result;
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        foreach (h.m[k]) `checkd(h.m[k].r, (AssocElem::u ^ 8'h5a));
      end
    end

    // Of member objects
    begin
      automatic MemberHolder h = new;
      int randomize_result;
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(h.m.r, MemberElem::u - 8'd3);
        `checkd(h.n.r, MemberElem::u - 8'd3);
      end
    end

    // Of the class of a member object
    begin
      automatic ForeignHolder h = new;
      int randomize_result;
      int changes;
      bit [7:0] last;
      last = Shared::s;
      changes = 0;
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        foreach (h.a[i]) `checkd(h.a[i].r, Shared::s);
        if (Shared::s != last) ++changes;
        last = Shared::s;
      end
      `checkd(changes > 2, 1);
    end

    // Of an array of a member object
    begin
      automatic NestHolder h = new;
      int randomize_result;
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(h.in.a[0].r, NestElem::u);
        `checkd(h.in.a[2].r, NestElem::u);
      end
      `checkd(h.in.a[0].pre_calls, 16);
      `checkd(h.in.a[0].post_calls, 16);
      `checkd(h.in.a[2].pre_calls, 16);
      `checkd(h.in.a[2].post_calls, 16);
    end

    // Its rand_mode off
    begin
      automatic ModeHolder h = new;
      int randomize_result;
      ModeElem::u = 8'd77;
      h.a[0].u.rand_mode(0);
      repeat (8) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(ModeElem::u, 77);
        foreach (h.a[i]) `checkd(h.a[i].r, 77);
      end
    end

    // The callbacks of the objects
    begin
      automatic CbHolder h = new;
      int randomize_result;
      repeat (4) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
      end
      foreach (h.a[i]) begin
        `checkd(h.a[i].v, CbElem::s);
        `checkd(h.a[i].pre_calls, 4);
        `checkd(h.a[i].post_calls, 4);
      end
      foreach (h.b[i]) begin
        `checkd(h.b[i].v < 60, 1);
        `checkd(h.b[i].pre_calls, 4);
        `checkd(h.b[i].post_calls, 4);
      end
    end

    // With inline constraints, the callbacks of the objects once each per call, and
    // post_randomize() only if it succeeds
    begin
      automatic CbHolder h = new;
      int randomize_result;
      randomize_result = h.randomize() with {a[0].v < 8'd200;};
      `checkd(randomize_result, 1);
      foreach (h.a[i]) begin
        `checkd(h.a[i].v, CbElem::s);
        `checkd(h.a[i].pre_calls, 1);
        `checkd(h.a[i].post_calls, 1);
      end
      foreach (h.b[i]) begin
        `checkd(h.b[i].pre_calls, 1);
        `checkd(h.b[i].post_calls, 1);
      end
      randomize_result = h.randomize() with {b[0].v > 8'd100;};
      `checkd(randomize_result, 0);
      foreach (h.a[i]) begin
        `checkd(h.a[i].pre_calls, 2);
        `checkd(h.a[i].post_calls, 1);
      end
      foreach (h.b[i]) begin
        `checkd(h.b[i].pre_calls, 2);
        `checkd(h.b[i].post_calls, 1);
      end
    end

    // A constraint_mode() call naming the objects' constraint, not executed
    begin
      automatic DeadModeHolder h = new;
      int randomize_result;
      int joint;
      joint = 0;
      if (0) h.a[1].c.constraint_mode(0);
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(h.a[2].v, DeadModeElem::s);
        if (h.a[0].v == DeadModeElem::s && h.a[1].v == DeadModeElem::s) ++joint;
      end
      `checkd(joint < 16, 1);
    end

    // The constraint of one object off
    begin
      automatic OffModeHolder h = new;
      int randomize_result;
      int joint;
      joint = 0;
      h.a[1].c.constraint_mode(0);
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(h.a[2].v, OffModeElem::s);
        if (h.a[0].v == OffModeElem::s) ++joint;
      end
      `checkd(joint < 16, 1);
    end

    // The rand_mode of a member of one object off
    begin
      automatic RandModeHolder h = new;
      int randomize_result;
      int joint;
      joint = 0;
      h.a[2].v.rand_mode(0);
      h.a[2].v = 8'd33;
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        if (RandModeElem::s == 33 && h.a[0].v == 33 && h.a[1].v == 33) ++joint;
      end
      `checkd(joint < 16, 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
