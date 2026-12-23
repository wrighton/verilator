// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The return from new() passes the values of its output and inout arguments to
// the actuals, as for any other subroutine (IEEE 1800-2023 13.5)

class Out;
  int a;
  function new(output int o, input int x);
    a = x;
    o = x + 1;
  endfunction
endclass

class InOut;
  function new(inout int io);
    io = io * 2;
  endfunction
endclass

class Two;
  function new(output int o1, output bit [4:0] o2, input int x);
    o1 = x;
    o2 = 5'(x);
  endfunction
endclass

class Base;
  int inbase;
  function new(output int o, input int x);
    o = x + 100;
  endfunction
endclass

int glob;

int idx_calls;
function automatic int idx();
  ++idx_calls;
  return 1;
endfunction

// An output passed back to a property of a derived class remains, as a write by a virtual method
// the base constructor calls does; a property with an initializer is initialized after the base
// constructor returns (IEEE 1800-2023 8.7)
class DerivedOwn extends Base;
  int own;
  function new(int x);
    super.new(own, x);
  endfunction
endclass

class DerivedDefault extends Base;
  int own = 7;
  function new(int x);
    super.new(own, x);
  endfunction
endclass

class DerivedThis extends Base;
  int own;
  function new(int x);
    super.new(this.own, x);
  endfunction
endclass

class DerivedElement extends Base;
  int own[3];
  function new(int x);
    super.new(own[idx()], x);
  endfunction
endclass

class Mid extends Base;
  function new(output int o, input int x);
    super.new(o, x);
  endfunction
endclass

class DerivedTwo extends Mid;
  int own[3];
  function new(int x);
    super.new(own[idx()], x);
  endfunction
endclass

class DerivedField extends Base;
  typedef struct {
    int f;
    int g;
  } s_t;
  s_t own;
  function new(int x);
    super.new(own.g, x);
  endfunction
endclass

class DerivedInBase extends Base;
  function new(int x);
    super.new(inbase, x);
  endfunction
endclass

class Base8;
  function new(output bit [7:0] o, input int x);
    o = 8'(x);
  endfunction
endclass

bit [3:0] glob4;

class DerivedConcat extends Base8;
  bit [3:0] own;
  function new(int x);
    super.new({own, glob4}, x);
  endfunction
endclass

class DerivedConcatLow extends Base8;
  bit [3:0] own;
  function new(int x);
    super.new({glob4, own}, x);
  endfunction
endclass

class DerivedGlobal extends Base;
  function new(int x);
    super.new(glob, x);
  endfunction
endclass

class Self;
  int id;
  function new(output Self p, input int i);
    p = null;
    id = i;
  endfunction
endclass

class Holder;
  int arr[3];
  int m;
endclass

// An output wider than the actual is cut to the actual's width
class Wide;
  bit [69:0] v;
  function new(output bit [69:0] o, input int x);
    o = {6'h25, 32'(x) * 32'h9e3779b1, ~32'(x)};
    v = o;
  endfunction
endclass

// A constructor whose argument constructs other objects of the class
class Nest;
  int id;
  function new(inout int a, input int b);
    id = a + b;
    a = a + 1;
  endfunction
  static function int idOf(Nest h);
    return h.id;
  endfunction
  static function Nest make(int v);
    Nest h;
    h = new(v, 0);
    h = new(h.id, 5);
    return h;
  endfunction
endclass

bit [15:0] pword;

// An output narrower than a part-select actual writes only the part-select
class PartOut;
  function new(output bit [3:0] o, input int x);
    pword[3:0] = 4'(x);
    o = 4'(x + 1);
  endfunction
endclass

class Par;
  int id;
  function new(inout int a, input int b);
    id = a + b;
    a = a + 1;
  endfunction
endclass

module t;
  // The output of any subroutine wider than its actual is cut to the actual's width
  function automatic bit [69:0] wide70(int x);
    return {6'h25, 32'(x) * 32'h9e3779b1, ~32'(x)};
  endfunction
  task automatic put70t(output bit [69:0] o, input int x);
    o = wide70(x);
  endtask
  function automatic void put70f(output bit [69:0] o, input int x);
    o = wide70(x);
  endfunction

  // Outputs of constructors called by concurrent copies of a task are passed back to the
  // actuals of each copy
  localparam int NPAR = 8;
  int par_res[NPAR];
  int par_olds[NPAR];
  task automatic par_run(int k);
    Par h;
    Par old;
    int v;
    v = k;
    h = new(v, 0);
    old = h;
    repeat (NPAR - k) #1;
    h = new(h.id, 10 * k);
    par_res[k] = h.id;
    par_olds[k] = old.id;
  endtask

  function automatic int make(int x);
    Out o;
    int r;
    o = new(r, x);
    return r;
  endfunction

  initial begin
    for (int x = 3; x < 300; x = x * 3 + 1) begin
      begin
        PartOut po;
        pword = 16'hffff;
        // verilator lint_off WIDTHTRUNC
        po = new(pword[11:4], x);
        // verilator lint_on WIDTHTRUNC
        `checkh(pword, {8'hf0, 4'(x + 1), 4'(x)});
      end
      begin
        bit [3:0] u4;
        bit signed [30:0] s31;
        bit [32:0] u33;
        // verilator lint_off WIDTHEXPAND
        put70t(u4, x);
        put70t(s31, x);
        put70t(u33, x);
        // verilator lint_on WIDTHEXPAND
        `checkh(u4, 4'(wide70(x)));
        `checkh(s31, 31'(wide70(x)));
        `checkh(u33, 33'(wide70(x)));
        // verilator lint_off WIDTHEXPAND
        put70f(u4, x + 1);
        put70f(s31, x + 1);
        put70f(u33, x + 1);
        // verilator lint_on WIDTHEXPAND
        `checkh(u4, 4'(wide70(x + 1)));
        `checkh(s31, 31'(wide70(x + 1)));
        `checkh(u33, 33'(wide70(x + 1)));
      end
      begin
        int m;
        Nest n;
        Nest old;
        m = x;
        n = new(m, 0);
        old = n;
        n = new(n.id, Nest::idOf(Nest::make(7)));
        `checkh(n.id, x + 12);
        `checkh(old.id, x + 1);
      end
      begin
        bit signed [0:0] s1;
        bit [3:0] u4;
        bit signed [3:0] s4;
        bit signed [30:0] s31;
        bit [32:0] u33;
        bit signed [62:0] s63;
        bit [63:0] u64;
        Wide w;
        // verilator lint_off WIDTHEXPAND
        w = new(s1, x);
        // verilator lint_on WIDTHEXPAND
        `checkh(s1, 1'(w.v));
        // verilator lint_off WIDTHEXPAND
        w = new(u4, x);
        // verilator lint_on WIDTHEXPAND
        `checkh(u4, 4'(w.v));
        // verilator lint_off WIDTHEXPAND
        w = new(s4, x);
        // verilator lint_on WIDTHEXPAND
        `checkh(s4, 4'(w.v));
        `checkh(s4 < 0, w.v[3]);
        // verilator lint_off WIDTHEXPAND
        w = new(s31, x);
        // verilator lint_on WIDTHEXPAND
        `checkh(s31, 31'(w.v));
        `checkh(s31 < 0, w.v[30]);
        // verilator lint_off WIDTHEXPAND
        w = new(u33, x);
        // verilator lint_on WIDTHEXPAND
        `checkh(u33, 33'(w.v));
        // verilator lint_off WIDTHEXPAND
        w = new(s63, x);
        // verilator lint_on WIDTHEXPAND
        `checkh(s63, 63'(w.v));
        `checkh(s63 < 0, w.v[62]);
        // verilator lint_off WIDTHEXPAND
        w = new(u64, x);
        // verilator lint_on WIDTHEXPAND
        `checkh(u64, 64'(w.v));
      end
      begin
        int r;
        Out o;
        r = 0;
        o = new(r, x);
        `checkh(r, x + 1);
        `checkh(o.a, x);
      end
      begin
        // The input is passed in before the output is passed out
        int r;
        Out o;
        r = x;
        o = new(r, r);
        `checkh(r, x + 1);
      end
      begin
        int s;
        InOut io;
        s = x;
        io = new(s);
        `checkh(s, x * 2);
      end
      begin
        int r;
        bit [4:0] f;
        Two tw;
        r = 0;
        f = 0;
        tw = new(r, f, x);
        `checkh(r, x);
        `checkh(f, 5'(x));
      end
      begin
        automatic DerivedOwn d = new(x);
        `checkh(d.own, x + 100);
      end
      begin
        automatic DerivedDefault d = new(x);
        `checkh(d.own, 7);
      end
      begin
        automatic DerivedThis d = new(x);
        `checkh(d.own, x + 100);
      end
      begin
        DerivedElement d;
        DerivedTwo dt;
        idx_calls = 0;
        d = new(x);
        `checkh(d.own[1], x + 100);
        `checkh(idx_calls, 1);
        dt = new(x);
        `checkh(dt.own[1], x + 100);
        `checkh(idx_calls, 2);
      end
      begin
        automatic DerivedField d = new(x);
        `checkh(d.own.g, x + 100);
      end
      begin
        automatic DerivedInBase d = new(x);
        `checkh(d.inbase, x + 100);
      end
      begin
        DerivedConcat d;
        DerivedConcatLow dl;
        glob4 = 0;
        d = new(x);
        `checkh(glob4, 4'(x));
        `checkh(d.own, 4'(x >> 4));
        glob4 = 0;
        dl = new(x);
        `checkh(glob4, 4'(x >> 4));
        `checkh(dl.own, 4'(x));
      end
      begin
        DerivedGlobal d;
        glob = 0;
        d = new(x);
        `checkh(glob, x + 100);
      end
      begin
        automatic Holder h = new;
        Out o;
        o = new(h.arr[1], x);
        `checkh(h.arr[1], x + 1);
        o = new(h.m, x);
        `checkh(h.m, x + 1);
      end
      begin
        int r;
        Out o;
        r = 0;
        o = Out::new(r, x);
        `checkh(r, x + 1);
      end
      begin
        automatic int made = make(x);
        `checkh(made, x + 1);
      end
      begin
        // The output is passed back before the object is assigned
        Self s;
        s = new(s, x);
        `checkh(s != null, 1'b1);
        `checkh(s.id, x);
      end
      begin
        // The output goes to the object the handle refers to before the assignment
        automatic int r = 0;
        automatic Out old = new(r, 0);
        Out o;
        o = old;
        o = new(o.a, x);
        `checkh(o.a, x);
        `checkh(old.a, x + 1);
      end
      begin
        automatic int q = 0;
        automatic Out o = new(q, x);
        `checkh(q, x + 1);
      end
    end
    for (int k = 1; k < NPAR; ++k) begin
      fork
        automatic int kk = k;
        par_run(kk);
      join_none
    end
    wait fork;
    for (int k = 1; k < NPAR; ++k) begin
      `checkh(par_res[k], 11 * k);
      `checkh(par_olds[k], k + 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
