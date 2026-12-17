// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A read through an argument passed by reference, before and after a write to the variable it
// refers to under its own name, reads the value written (IEEE 1800-2023 13.5.2)
package P;
  int x;
endpackage

// Called through a virtual interface, so in each instance by calls not seen
interface I;
  function automatic int g(const ref int r);
    int a;
    int b;
    a = r;
    P::x = 27;
    b = r;
    g = a * 100 + b;
  endfunction
endinterface

module t;
  I ia ();
  I ib ();
  virtual I vi;
  int ua[4];
  int i1;
  int a;
  int count;
  byte bt;
  string ms;
  real mr;
  int mq[$];
  class C;
    static function int pkgVar(const ref int r);
      int a;
      int b;
      a = r;
      P::x = 11;
      b = r;
      pkgVar = a * 100 + b;
    endfunction
    static function int moduleElem(ref int a1[4]);
      int a;
      int b;
      a = a1[i1];
      ua[i1] = 7;
      b = a1[i1];
      moduleElem = a * 100 + b;
    endfunction
    task instTask(const ref int r, input int k, output int o);
      int a;
      if (k != 0) begin
        a = r;
        P::x = 13;
        o = a * 100 + r;
        #1;
        if (k == 5) $stop;
        if (k == 6) $stop;
      end
    endtask
    // Never called with the variable it writes, so it may still assume no aliasing
    static function int noAlias(const ref int r, input int n);
      int s;
      s = 0;
      for (int i = 0; i < n; ++i) begin
        s += r;
        ++count;
      end
      return s;
    endfunction
    static function void setX(int v);
      P::x = v;
    endfunction
    // Reads around a call writing the variable its argument refers to
    static function int viaCallee(const ref int r);
      int a;
      int b;
      a = r;
      setX(15);
      b = r;
      viaCallee = a * 100 + b;
    endfunction
    // May be called through a derived class, so bound to any variable of its kind
    virtual function int virt(const ref int r);
      int a;
      int b;
      a = r;
      P::x = 17;
      b = r;
      virt = a * 100 + b;
    endfunction
    // Accesses no variable of the kind of its argument
    // Reads around a write to a variable of the model of the kind of storage of the argument
    virtual function bit virtStr(const ref string r);
      string a;
      string b;
      a = r;
      ms = "b";
      b = r;
      virtStr = a != b;
    endfunction
    virtual function bit virtReal(const ref real r);
      real a;
      real b;
      a = r;
      mr = 2.0;
      b = r;
      virtReal = a != b;
    endfunction
    virtual function int virtOther(const ref byte r);
      ++count;
      virtOther = int'(r);
    endfunction
    virtual function void setXVirt(int v);
      ++bt;
    endfunction
    static function void setXVia(int v);
      setX(v);
    endfunction
    // Reads around a call to a function calling one writing the variable its argument refers to
    static function int viaCallee2(const ref int r);
      int a;
      int b;
      a = r;
      setXVia(29);
      b = r;
      viaCallee2 = a * 100 + b;
    endfunction
    // Reads around a call to a method that may be overridden, accessing nothing of its kind
    virtual function int virtVia(const ref int r);
      int a;
      int b;
      a = r;
      setXVirt(31);
      b = r;
      virtVia = a * 100 + b;
    endfunction
    // Called only by fwdSource, which passes on its own argument
    static function int fwdTarget(const ref int r);
      int a;
      int b;
      a = r;
      P::x = 21;
      b = r;
      fwdTarget = a * 100 + b;
    endfunction
    static function int fwdSource(ref int r);
      fwdSource = fwdTarget(r);
    endfunction
    // Bound to an element of a queue it writes under its own name
    static function int viaQueue(const ref int r);
      int a;
      int b;
      a = r;
      mq[0] = 13;
      b = r;
      viaQueue = a * 100 + b;
    endfunction
    // Reads around a call to a method that may be overridden
    static function int viaVirtual(const ref int r, C c);
      int a;
      int b;
      a = r;
      c.setXVirt(19);
      b = r;
      viaVirtual = a * 100 + b;
    endfunction
  endclass
  // Overrides methods of C, called through a handle of C
  class D extends C;
    function int virt(const ref int r);
      int a;
      int b;
      a = r;
      P::x = 23;
      b = r;
      virt = a * 100 + b;
    endfunction
    function void setXVirt(int v);
      P::x = v;
    endfunction
    function int virtVia(const ref int r);
      virtVia = super.virtVia(r);
    endfunction
    function bit virtStr(const ref string r);
      virtStr = super.virtStr(r);
    endfunction
    function bit virtReal(const ref real r);
      virtReal = super.virtReal(r);
    endfunction
    function int virtOther(const ref byte r);
      ++count;
      virtOther = int'(r) + 1;
    endfunction
  endclass
  initial begin
    C c;
    D d;
    int s;
    P::x = 3;
    s = C::pkgVar(P::x);
    `checkd(s, 311);
    i1 = 2;
    ua = '{0, 0, 5, 0};
    s = C::moduleElem(ua);
    `checkd(s, 507);
    c = new;
    P::x = 3;
    c.instTask(P::x, 1, s);
    `checkd(s, 313);
    a = 2;
    s = C::noAlias(a, 5);
    `checkd(s, 10);
    `checkd(count, 5);
    P::x = 3;
    s = C::viaCallee(P::x);
    `checkd(s, 315);
    P::x = 3;
    s = C::fwdSource(P::x);
    `checkd(s, 321);
    mq = '{4};
    s = C::viaQueue(mq[0]);
    `checkd(s, 413);
    P::x = 3;
    s = c.virt(P::x);
    `checkd(s, 317);
    bt = 8'd6;
    s = c.virtOther(bt);
    `checkd(s, 6);
    d = new;
    c = d;
    ms = "a";
    s = int'(c.virtStr(ms));
    `checkd(s, 1);
    mr = 1.0;
    s = int'(c.virtReal(mr));
    `checkd(s, 1);
    P::x = 3;
    s = c.virt(P::x);
    `checkd(s, 323);
    P::x = 3;
    s = C::viaVirtual(P::x, c);
    `checkd(s, 319);
    P::x = 3;
    s = C::viaCallee2(P::x);
    `checkd(s, 329);
    P::x = 3;
    s = c.virtVia(P::x);
    `checkd(s, 331);
    vi = ib;
    P::x = 3;
    s = vi.g(P::x);
    `checkd(s, 327);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
