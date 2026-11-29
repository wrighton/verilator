// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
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

// Of rand member objects of a class randomize() is called on before
class DirectElem;
  static rand bit [7:0] u;
  rand bit [7:0] r;
  constraint c {r == u + 8'd7;}
endclass

class DirectHolder;
  rand DirectElem m;
  rand DirectElem n;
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

    // Of member objects of a class randomize() is called on before
    begin
      automatic DirectElem e = new;
      automatic DirectHolder h = new;
      int randomize_result;
      repeat (16) begin
        randomize_result = e.randomize();
        `checkd(randomize_result, 1);
        `checkd(e.r, DirectElem::u + 8'd7);
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(h.m.r, DirectElem::u + 8'd7);
        `checkd(h.n.r, DirectElem::u + 8'd7);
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

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
