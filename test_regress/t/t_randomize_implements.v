// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface class Getter;
  pure virtual function int get();
endclass

interface class Named;
endclass

interface class Sized;
  pure virtual function int size();
endclass

class Impl implements Getter;
  rand int m_x;
  rand int m_y;
  static rand int s_z;
  rand int m_s;
  constraint c_x {m_x inside {[1 : 9]};}
  static constraint c_s {m_s < 100;}
  virtual function int get();
    return m_x;
  endfunction
endclass

class Derived extends Impl;
  rand int m_w;
  constraint c_w {m_w == m_x + 1;}
endclass

interface class Tagged;
endclass

class Tag implements Tagged;
  rand int m_t;
endclass

class SubTag extends Tag;
  static constraint c_t {m_t < 10;}
endclass

interface class Holdable;
endclass

class Root;
  int m_r;
endclass

class Ext extends Root implements Holdable;
  rand int m_e;
  constraint c_e {m_e == 2;}
endclass

class Plain implements Holdable;
  rand int m_p;
endclass

class Holder;
  rand Holdable m_h;
endclass

class Multi implements Named, Sized;
  rand int m_v;
  constraint c_v {m_v == 3;}
  virtual function int size();
    return m_v;
  endfunction
endclass

module t;
  int res;

  initial begin
    // Test: constraints, rand_mode() and constraint_mode() of a class implementing an interface class
    begin
      static Impl impl = new;
      res = impl.randomize();
      `checkd(res, 1);
      `checkd(impl.m_x inside {[1 : 9]}, 1);
      impl.rand_mode(0);
      impl.m_x = 5;
      impl.m_y = 6;
      res = impl.randomize();
      `checkd(res, 1);
      `checkd(impl.m_x, 5);
      `checkd(impl.m_y, 6);
      impl.rand_mode(1);
      impl.m_y.rand_mode(0);
      `checkd(impl.m_y.rand_mode(), 0);
      impl.constraint_mode(0);
      `checkd(impl.c_x.constraint_mode(), 0);
      res = impl.randomize() with {m_x == 77;};
      `checkd(res, 1);
      `checkd(impl.m_x, 77);
      `checkd(impl.m_y, 6);
      impl.c_x.constraint_mode(1);
      res = impl.randomize() with {m_x == 77;};
      `checkd(res, 0);
      impl.s_z.rand_mode(0);
      Impl::s_z = 9;
      res = impl.randomize();
      `checkd(res, 1);
      `checkd(Impl::s_z, 9);
      impl.c_s.constraint_mode(0);
      `checkd(impl.c_s.constraint_mode(), 0);
      res = impl.randomize() with {m_s == 500;};
      `checkd(res, 1);
      `checkd(impl.m_s, 500);
    end
    // Test: a class derived from one implementing an interface class
    begin
      static Derived der = new;
      res = der.randomize();
      `checkd(res, 1);
      `checkd(der.m_x inside {[1 : 9]}, 1);
      `checkd(der.m_w, der.m_x + 1);
      der.c_w.constraint_mode(0);
      res = der.randomize() with {m_w == 0;};
      `checkd(res, 1);
      `checkd(der.m_w, 0);
    end
    // Test: a static constraint of a class derived from one implementing an interface class
    begin
      static SubTag sub_tag = new;
      sub_tag.c_t.constraint_mode(0);
      res = sub_tag.randomize() with {m_t == 20;};
      `checkd(res, 1);
      `checkd(sub_tag.m_t, 20);
    end
    // Test: a class implementing several interface classes
    begin
      static Multi multi = new;
      res = multi.randomize();
      `checkd(res, 1);
      `checkd(multi.m_v, 3);
      multi.constraint_mode(0);
      res = multi.randomize() with {m_v == 4;};
      `checkd(res, 1);
      `checkd(multi.m_v, 4);
    end
    // Test: a random handle of an interface class that a class with constraints implements
    // after extending another class, holding an object without constraints
    begin
      static Holder holder = new;
      static Plain plain = new;
      static Ext ext = new;
      static Holdable holdable = plain;
      holder.m_h = plain;
      plain.m_p = 0;
      res = holder.randomize();
      `checkd(res, 1);
      `checkd(plain.m_p != 0, 1);
      plain.m_p = 0;
      res = holdable.randomize();
      `checkd(res, 1);
      `checkd(plain.m_p != 0, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
