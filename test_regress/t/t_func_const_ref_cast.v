// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A cast connected to a const ref argument. IEEE 1800-2023 13.5.2 requires a variable there.
// The cast is accepted with a NONSTD warning, and the argument references a copy of the cast's
// value, which a later change of the operand does not change.

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;

  typedef bit [6:0] f_t[3:1];
  f_t fa;
  function automatic bit [6:0] fixedRead(const ref f_t x);
    fa[2] = 7'd99;
    return x[2];
  endfunction
  initial begin
    bit [6:0] r;
    fa = '{7'd19, 7'd34, 7'd10};
    r = fixedRead(f_t'(fa));
    `checkd(r, 34);
    `checkd(fa[2], 99);
  end

  typedef struct {
    int a;
    string s;
    int arr[3];
  } s_t;
  s_t sv;
  function automatic int structRead(const ref s_t x);
    sv.a = 99;
    return x.a;
  endfunction
  initial begin
    int r;
    sv.a = 19;
    r = structRead(s_t'(sv));
    `checkd(r, 19);
    sv.a = 19;
    r = structRead(type(sv)'(sv));
    `checkd(r, 19);
  end

  real rv;
  function automatic real realRead(const ref real x);
    rv = 9.5;
    return x;
  endfunction
  initial begin
    real r;
    rv = 1.5;
    r = realRead(real'(rv));
    `checkr(r, 1.5);
  end

  typedef enum {
    E19 = 19,
    E99 = 99
  } e_t;
  e_t ev;
  function automatic e_t enumRead(const ref e_t x);
    ev = E99;
    return x;
  endfunction
  initial begin
    e_t r;
    ev = E19;
    r = enumRead(e_t'(ev));
    `checkd(r, E19);
  end

  logic [32:0] pv;
  function automatic logic [32:0] packedRead(const ref logic [32:0] x);
    pv = 33'h1_0000_0063;
    return x;
  endfunction
  initial begin
    logic [32:0] r;
    pv = 33'h1_0000_0013;
    r = packedRead(33'(pv));
    `checkd(r, 33'h1_0000_0013);
  end

  function automatic int memberRead(const ref int x);
    sv.a = 99;
    return x;
  endfunction
  initial begin
    int r;
    sv.a = 19;
    r = memberRead(s_t'(sv).a);
    `checkd(r, 19);
  end

  function automatic int elementRead(const ref int x);
    sv.arr[1] = 99;
    return x;
  endfunction
  initial begin
    int r;
    sv.arr = '{1, 19, 3};
    r = elementRead(s_t'(sv).arr[1]);
    `checkd(r, 19);
  end

  bit [31:0] ub;
  bit signed [6:0] sb;
  function automatic bit [31:0] unsignedBitsRead(const ref bit [31:0] x);
    ub = 99;
    return x;
  endfunction
  function automatic bit signed [6:0] signedBitsRead(const ref bit signed [6:0] x);
    sb = 7'sd33;
    return x;
  endfunction
  initial begin
    bit [31:0] r;
    bit signed [6:0] rs;
    ub = 19;
    r = unsignedBitsRead(unsigned'(ub));
    `checkd(r, 19);
    ub = 19;
    r = unsignedBitsRead($unsigned(ub));
    `checkd(r, 19);
    sb = 7'sd19;
    rs = signedBitsRead(signed'(sb));
    `checkd(rs, 7'sd19);
  end

  int iv;
  function automatic int intRead(const ref int x);
    return x;
  endfunction
  initial begin
    int r;
    iv = 19;
    r = intRead(int'(iv + 1));
    `checkd(r, 20);
  end

  // A constant function with a ref argument is an extension (IEEE 1800-2023 13.4.3)
  localparam int P = intRead(int'(3));
  function automatic int defaultRead(int a = intRead(int'(iv)));
    return a;
  endfunction
  initial begin
    int r;
    r = P;
    `checkd(r, 3);
    iv = 19;
    r = defaultRead();
    `checkd(r, 19);
  end

  class C;
    static C cur;
    static C other;
    int v;
    function new(int v);
      this.v = v;
    endfunction
    static function int handleRead(const ref C x);
      cur = other;
      return x.v;
    endfunction
  endclass
  initial begin
    int r;
    C::cur = new(19);
    C::other = new(99);
    r = C::handleRead(C'(C::cur));
    `checkd(r, 19);
    `checkd(C::cur.v, 99);
  end

  class K;
    static K cur;
    int v;
    s_t sv;
    f_t fa;
    static function bit [6:0] propertyArrayRead(const ref f_t x);
      cur.fa[2] = 7'd99;
      return x[2];
    endfunction
    static function int propertyRead(const ref int x);
      cur.v = 99;
      cur.sv.a = 99;
      return x;
    endfunction
    static function int propertyStructRead(const ref s_t x);
      cur.sv.a = 99;
      return x.a;
    endfunction
  endclass
  initial begin
    int r;
    K::cur = new;
    K::cur.sv.a = 19;
    r = K::propertyStructRead(s_t'(K::cur.sv));
    `checkd(r, 19);
    K::cur.sv.a = 19;
    r = K::propertyRead(s_t'(K::cur.sv).a);
    `checkd(r, 19);
    K::cur.fa = '{7'd19, 7'd34, 7'd10};
    r = int'(K::propertyArrayRead(f_t'(K::cur.fa)));
    `checkd(r, 34);
  end
  initial begin
    int r;
    // A property of the object a cast handle selects is a variable
    K::cur = new;
    K::cur.v = 19;
    r = K::propertyRead(K'(K::cur).v);
    `checkd(r, 99);
  end

  int tv[3];
  task automatic delayedRead(const ref int x[3], output int r);
    #2;
    r = x[1];
  endtask
  initial begin
    int r;
    tv = '{19, 34, 10};
    fork
      delayedRead(type(tv)'(tv), r);
      #1 tv[1] = 99;
    join
    `checkd(r, 34);
    `checkd(tv[1], 99);
  end

  initial begin
    #10;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
