// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A static randc variable has one cycle, whichever object randomizes it
// (IEEE 1800-2023 18.4)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Checks that each run of n successive values is one cycle
class Cycle;
  int n;
  int count = 0;
  bit [3:0] seen = 0;
  function new(int n);
    this.n = n;
  endfunction
  function void add(bit [1:0] v);
    `checkd(seen[v], 0);
    seen[v] = 1;
    count++;
    if (count % n == 0) seen = 0;
  endfunction
endclass

// Without constraints
class Basic;
  randc static bit [1:0] c;
  rand bit [3:0] v;
endclass

// Randomized through a rand handle of a class without constraints
class Elem;
  randc static bit [1:0] c;
  rand bit [3:0] v;
endclass

class Holder;
  rand Elem a[1];
  function new();
    a[0] = new;
  endfunction
endclass

// Objects of the class held by several rand handles: one value in each call of the holder
class Holders;
  rand Elem a[2];
  rand Elem b[1];
  function new();
    foreach (a[i]) a[i] = new;
    foreach (b[i]) b[i] = new;
  endfunction
endclass

// Randomizes an object of the class in post_randomize(), a call of its own
class Nest;
  rand Elem a[1];
  Elem e;
  bit [1:0] held;
  function new();
    a[0] = new;
    e = new;
  endfunction
  function void post_randomize();
    held = Elem::c;
    void'(e.randomize());
  endfunction
endclass

// With constraints
class Con;
  randc static bit [1:0] c;
  rand bit [3:0] v;
  constraint c_c {c != 0;}
endclass

// randomize() with on a class without constraints
class NoCon;
  randc static bit [1:0] c;
  rand bit [3:0] v;
endclass

// A static and a non-static randc variable
class Mix;
  randc static bit [1:0] s;
  randc bit [1:0] n;
endclass

class MixCon;
  randc static bit [1:0] s;
  randc bit [1:0] n;
  constraint c_sn {
    s != 0;
    n != 0;
  }
endclass

// Inherited by a class with its own static randc variable
class Base;
  randc static bit [1:0] c;
endclass

class Derived extends Base;
  randc static bit [1:0] d;
  rand bit [3:0] v;
endclass

class BaseCon;
  randc static bit [1:0] c;
  constraint c_c {c != 0;}
endclass

class DerivedCon extends BaseCon;
  randc static bit [1:0] d;
  rand bit [3:0] v;
  constraint c_d {
    d != 0;
    v < 4'd9;
  }
endclass

// Of a class with constraints, objects held by rand handles, each of them solved by itself
class ElemCon;
  randc static bit [1:0] c;
  randc static bit [1:0] s[2];
  rand bit [3:0] v;
  constraint c_c {
    c != 2'd0;
    foreach (s[i]) s[i] != 2'd0;
  }
endclass

class HoldersCon;
  rand ElemCon a[2];
  rand ElemCon b[1];
  function new();
    foreach (a[i]) a[i] = new;
    foreach (b[i]) b[i] = new;
  endfunction
endclass

// A static randc array a constraint names
class ArrCon;
  randc static bit [1:0] s[2];
  constraint c_s {foreach (s[i]) s[i] != 2'd3;}
endclass

module t;
  // Test: direct randomize() of two objects
  initial begin
    automatic Basic b1 = new;
    automatic Basic b2 = new;
    automatic Cycle cyc = new(4);
    automatic int randomize_result;
    for (int i = 0; i < 32; ++i) begin
      if (i % 2 == 0) randomize_result = b1.randomize();
      else randomize_result = b2.randomize();
      `checkd(randomize_result, 1);
      cyc.add(Basic::c);
    end
  end

  // Test: a holder's randomize() alternating with the element class's
  initial begin
    automatic Holder h = new;
    automatic Elem e = new;
    automatic Cycle cyc = new(4);
    automatic int randomize_result;
    for (int i = 0; i < 32; ++i) begin
      if (i % 2 == 0) randomize_result = h.randomize();
      else randomize_result = e.randomize();
      `checkd(randomize_result, 1);
      cyc.add(Elem::c);
    end
  end

  // Test: a holder of several objects of the class
  initial begin
    automatic Holders h = new;
    automatic Cycle cyc = new(4);
    automatic int randomize_result;
    for (int i = 0; i < 32; ++i) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      cyc.add(Elem::c);
    end
  end

  // Test: a call randomizing the class's objects, and one from its post_randomize()
  initial begin
    automatic Nest n = new;
    automatic Cycle cyc = new(4);
    automatic int randomize_result;
    for (int i = 0; i < 16; ++i) begin
      randomize_result = n.randomize();
      `checkd(randomize_result, 1);
      cyc.add(n.held);
      cyc.add(Elem::c);
    end
  end

  // Test: randomize() with alternating with randomize(), on two objects
  initial begin
    automatic Con o1 = new;
    automatic Con o2 = new;
    automatic Cycle cyc = new(3);
    automatic int randomize_result;
    for (int i = 0; i < 24; ++i) begin
      automatic Con o = (i % 2 == 0) ? o1 : o2;
      if ((i / 2) % 2 == 0) begin
        randomize_result = o.randomize() with {v < 4'd5;};
        `checkd(o.v < 4'd5, 1);
      end
      else begin
        randomize_result = o.randomize();
      end
      `checkd(randomize_result, 1);
      `checkd(Con::c == 0, 0);
      cyc.add(Con::c);
      // A failed call does not use up a value
      randomize_result = o.randomize() with {c == 0;};
      `checkd(randomize_result, 0);
    end
  end

  // Test: randomize() with on two objects of a class without constraints
  initial begin
    automatic NoCon o1 = new;
    automatic NoCon o2 = new;
    automatic Cycle cyc = new(4);
    automatic int randomize_result;
    for (int i = 0; i < 32; ++i) begin
      if (i % 2 == 0) begin
        randomize_result = o1.randomize() with {v < 4'd5;};
        `checkd(o1.v < 4'd5, 1);
      end
      else begin
        randomize_result = o2.randomize() with {v > 4'd9;};
        `checkd(o2.v > 4'd9, 1);
      end
      `checkd(randomize_result, 1);
      cyc.add(NoCon::c);
    end
  end

  // Test: the static variable cycles once for both objects, the other once for each
  initial begin
    automatic Mix m1 = new;
    automatic Mix m2 = new;
    automatic MixCon mc1 = new;
    automatic MixCon mc2 = new;
    automatic Cycle s_cyc = new(4);
    automatic Cycle n1_cyc = new(4);
    automatic Cycle n2_cyc = new(4);
    automatic Cycle cs_cyc = new(3);
    automatic Cycle cn1_cyc = new(3);
    automatic Cycle cn2_cyc = new(3);
    automatic int randomize_result;
    for (int i = 0; i < 48; ++i) begin
      if (i % 2 == 0) begin
        randomize_result = m1.randomize();
        `checkd(randomize_result, 1);
        n1_cyc.add(m1.n);
        randomize_result = mc1.randomize();
        `checkd(randomize_result, 1);
        cn1_cyc.add(mc1.n);
      end
      else begin
        randomize_result = m2.randomize();
        `checkd(randomize_result, 1);
        n2_cyc.add(m2.n);
        randomize_result = mc2.randomize();
        `checkd(randomize_result, 1);
        cn2_cyc.add(mc2.n);
      end
      s_cyc.add(Mix::s);
      cs_cyc.add(MixCon::s);
    end
  end

  // Test: a holder of several objects of a class with constraints
  initial begin
    automatic HoldersCon h = new;
    automatic Cycle c_cyc = new(3);
    automatic Cycle s0_cyc = new(3);
    automatic Cycle s1_cyc = new(3);
    automatic int randomize_result;
    for (int i = 0; i < 24; ++i) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      c_cyc.add(ElemCon::c);
      s0_cyc.add(ElemCon::s[0]);
      s1_cyc.add(ElemCon::s[1]);
    end
  end

  // Test: a static randc array a constraint names, each element of its own cycle
  initial begin
    automatic ArrCon a1 = new;
    automatic ArrCon a2 = new;
    automatic Cycle s0_cyc = new(3);
    automatic Cycle s1_cyc = new(3);
    automatic int randomize_result;
    for (int i = 0; i < 24; ++i) begin
      if (i % 2 == 0) randomize_result = a1.randomize();
      else randomize_result = a2.randomize();
      `checkd(randomize_result, 1);
      `checkd(ArrCon::s[0] != 2'd3, 1'b1);
      `checkd(ArrCon::s[1] != 2'd3, 1'b1);
      s0_cyc.add(ArrCon::s[0]);
      s1_cyc.add(ArrCon::s[1]);
    end
  end

  // Test: objects of a base class and of a derived class
  initial begin
    automatic Base b = new;
    automatic Derived d1 = new;
    automatic Derived d2 = new;
    automatic BaseCon bc = new;
    automatic DerivedCon dc1 = new;
    automatic DerivedCon dc2 = new;
    automatic Cycle c_cyc = new(4);
    automatic Cycle d_cyc = new(4);
    automatic Cycle cc_cyc = new(3);
    automatic Cycle cd_cyc = new(3);
    automatic int randomize_result;
    for (int i = 0; i < 48; ++i) begin
      case (i % 3)
        0: begin
          randomize_result = b.randomize();
          `checkd(randomize_result, 1);
          randomize_result = bc.randomize();
          `checkd(randomize_result, 1);
        end
        1: begin
          randomize_result = d1.randomize();
          `checkd(randomize_result, 1);
          d_cyc.add(Derived::d);
          randomize_result = dc1.randomize();
          `checkd(randomize_result, 1);
          cd_cyc.add(DerivedCon::d);
        end
        default: begin
          randomize_result = d2.randomize();
          `checkd(randomize_result, 1);
          d_cyc.add(Derived::d);
          randomize_result = dc2.randomize() with {v > 4'd2;};
          `checkd(randomize_result, 1);
          `checkd(dc2.v > 4'd2, 1);
          cd_cyc.add(DerivedCon::d);
        end
      endcase
      c_cyc.add(Base::c);
      cc_cyc.add(BaseCon::c);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
