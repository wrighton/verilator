// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2020 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class ClsNoArg;
  const int imembera;  // Ok for new() to assign to a const
  function new();
    int other = other_func();
    imembera = 5;
    if (other != 6) $stop;
  endfunction : new
  class InnerNoArg;
    const int imembera;
    function new();
      int other = other_func();
      imembera = 5;
      if (other != 6) $stop;
    endfunction
    function int other_func();
      return 6;
    endfunction
  endclass
  function int other_func();
    return 6;
  endfunction
endclass

class ClsArg;
  int imembera;
  function new(int i);
    imembera = i + 1;
  endfunction
  function int geta;
    return imembera;
  endfunction
  static function ClsArg create6;
    ClsArg obj;
    obj = new(6 - 1);
    return obj;
  endfunction
endclass

class Cls2Arg;
  int imembera;
  int imemberb;
  function new(int i, int j);
    imembera = i + 1;
    imemberb = j + 2;
  endfunction

  function Cls2Arg clone();
    Cls2Arg ret;
    ret = new(imembera, imemberb);
    return ret;
  endfunction
endclass

// An argument of new() is assigned to its formal, so it takes the formal's
// width and signedness (IEEE 1800-2023 10.8)
// verilator lint_off WIDTHTRUNC
class Unsigned #(
    int W = 1
);
  bit [W-1:0] a;
  function new(bit [W-1:0] a);
    this.a = a;
  endfunction
endclass

class Signed #(
    int W = 1
);
  bit signed [W-1:0] a;
  function new(bit signed [W-1:0] a);
    this.a = a;
  endfunction
endclass

class Five;
  bit [4:0] a;
  function new(bit [4:0] a);
    this.a = a;
  endfunction
endclass

// verilator lint_off ASCRANGE
class Ascending;
  bit [0:4] a;
  function new(bit [0:4] a);
    this.a = a;
  endfunction
endclass
// verilator lint_on ASCRANGE

class Offset;
  bit [7:3] a;
  function new(bit [7:3] a);
    this.a = a;
  endfunction
endclass

class Mask;
  bit [4:0] a;
  function new(bit [4:0] a);
    this.a = a & 5'h1f;
  endfunction
endclass

class Ref;
  function new(ref bit [4:0] r, input bit [4:0] a);
    r = 64'(a);
  endfunction
endclass

class Long;
  longint r;
  function new(bit signed [39:0] a);
    r = 64'(a);
  endfunction
endclass

typedef enum bit [2:0] {
  E0,
  E1,
  E2,
  E3,
  E4,
  E5,
  E6,
  E7
} e_t;

class Enum;
  e_t e;
  function new(e_t e);
    this.e = e;
  endfunction
endclass

typedef struct packed {
  bit [2:0] hi;
  bit [3:0] lo;
} s_t;

class Struct;
  s_t s;
  function new(s_t s);
    this.s = s;
  endfunction
endclass

class Base;
  bit [7:0] a;
  function new(bit [4:0] a);
    this.a = 8'(a);
  endfunction
endclass

class Derived extends Base;
  function new(int unsigned x);
    super.new(x);
  endfunction
endclass

class Dflt;
  bit [4:0] a;
  bit [2:0] b;
  function new(bit [4:0] a, bit [2:0] b = 3'd5);
    this.a = a;
    this.b = b;
  endfunction
endclass
// verilator lint_on WIDTHTRUNC

module t;
  function automatic bit [95:0] low(bit [95:0] x, int w);
    return x & ((96'b1 << w) - 1);
  endfunction
  function automatic bit [95:0] sext(bit [95:0] x, int w);
    bit [95:0] m = (96'b1 << w) - 1;
    return x[w-1] ? (x & m) | ~m : x & m;
  endfunction

  int calls = 0;
  function automatic int unsigned count(int unsigned x);
    ++calls;
    return x;
  endfunction

  covergroup cg(bit [4:0] lim) with function sample (bit [4:0] x);
    cp: coverpoint x iff (x == lim) {bins lo = {[0:15]}; bins hi = {[16:31]};}
  endgroup

  initial begin
    ClsNoArg c1;
    ClsArg c2;
    Cls2Arg c3;
    Cls2Arg c4;
    automatic ClsNoArg::InnerNoArg c5 = new;

    c1 = new;
    if (c1.imembera != 5) $stop;

    c2 = new(3 - 1);
    if (c2.imembera != 3) $stop;
    if (c2.geta() != 3) $stop;

    c2 = ClsArg::create6();
    if (c2.imembera != 6) $stop;
    if (c2.geta() != 6) $stop;

    c3 = new(4, 5);
    if (c3.imembera != 5) $stop;
    if (c3.imemberb != 7) $stop;

    c4 = c3.clone();
    if (c4.imembera != 6) $stop;
    if (c4.imemberb != 9) $stop;

    c5 = new;
    if (c5.imembera != 5) $stop;

    // Actuals wider than their formals, with bits set above the formal's width
    // verilator lint_off WIDTHTRUNC
    begin
      automatic bit [95:0] x = 96'hfedcba98_76543210_0f1e2d3b;
      repeat (20) begin
        automatic int unsigned v = x[31:0];
        begin
          automatic Unsigned #(1) u = new(x);
          `checkh(96'(u.a), low(x, 1));
        end
        begin
          automatic Unsigned #(3) u = new(x);
          `checkh(96'(u.a), low(x, 3));
        end
        begin
          automatic Unsigned #(5) u = new(x);
          `checkh(96'(u.a), low(x, 5));
        end
        begin
          automatic Unsigned #(8) u = new(x);
          `checkh(96'(u.a), low(x, 8));
        end
        begin
          automatic Unsigned #(33) u = new(x);
          `checkh(96'(u.a), low(x, 33));
        end
        begin
          automatic Unsigned #(40) u = new(x);
          `checkh(96'(u.a), low(x, 40));
        end
        begin
          automatic Unsigned #(65) u = new(x);
          `checkh(96'(u.a), low(x, 65));
        end
        begin
          automatic Unsigned #(70) u = new(x);
          `checkh(96'(u.a), low(x, 70));
        end
        begin
          automatic Signed #(1) s = new(x);
          `checkh(96'(s.a), sext(x, 1));
        end
        begin
          automatic Signed #(5) s = new(x);
          `checkh(96'(s.a), sext(x, 5));
        end
        begin
          automatic Signed #(8) s = new(x);
          `checkh(96'(s.a), sext(x, 8));
        end
        begin
          automatic Signed #(33) s = new(x);
          `checkh(96'(s.a), sext(x, 33));
        end
        begin
          automatic Signed #(40) s = new(x);
          `checkh(96'(s.a), sext(x, 40));
        end
        begin
          automatic Signed #(65) s = new(x);
          `checkh(96'(s.a), sext(x, 65));
        end
        begin
          automatic Signed #(70) s = new(x);
          `checkh(96'(s.a), sext(x, 70));
        end
        begin
          automatic Five f = new(v);
          `checkh(8'(f.a), 8'(low(x, 5)));
        end
        begin
          automatic Five f = new(5'(v));
          `checkh(8'(f.a), 8'(low(x, 5)));
        end
        begin
          automatic Five f = new(v[4:0]);
          `checkh(8'(f.a), 8'(low(x, 5)));
        end
        begin
          automatic Five f = new(v & 32'h1f);
          `checkh(8'(f.a), 8'(low(x, 5)));
        end
        begin
          automatic bit [4:0] p = x[4:0];
          automatic bit [4:0] q = x[12:8];
          automatic Five f = new(p + q);
          `checkh(8'(f.a), 8'((8'(p) + 8'(q)) & 8'h1f));
        end
        begin
          automatic Five f = new(5'(count(v)));
          `checkh(8'(f.a), 8'(low(x, 5)));
        end
        begin
          automatic Five f = Five::new(v);
          `checkh(8'(f.a), 8'(low(x, 5)));
        end
        begin
          // A local of the formal's type as control
          automatic bit [4:0] t5 = v;
          automatic Five f = new(t5);
          `checkh(8'(f.a), 8'(low(x, 5)));
        end
        begin
          automatic Ascending f = new(v);
          `checkh(8'(f.a), 8'(low(x, 5)));
        end
        begin
          automatic Offset f = new(v);
          `checkh(8'(f.a), 8'(low(x, 5)));
        end
        begin
          automatic Mask m = new(v);
          `checkh(8'(m.a), 8'(low(x, 5)));
        end
        begin
          automatic bit [4:0] r5 = '0;
          automatic Ref r = new(r5, v);
          `checkh(8'(r5), 8'(low(x, 5)));
        end
        begin
          automatic Long l = new(x);
          `checkh(l.r, 64'(sext(x, 40)));
        end
        begin
          automatic Enum en = new(e_t'(v));
          `checkh(8'(en.e), 8'(low(x, 3)));
        end
        begin
          automatic Struct st = new(v);
          `checkh(8'(st.s), 8'(low(x, 7)));
          `checkh(st.s.hi, 3'(x[6:4]));
        end
        begin
          automatic Derived d = new(v);
          `checkh(d.a, 8'(low(x, 5)));
        end
        begin
          automatic Dflt df = new(v);
          `checkh(8'(df.a), 8'(low(x, 5)));
          `checkh(df.b, 3'd5);
          df = new(v, v);
          `checkh(8'(df.b), 8'(low(x, 3)));
        end
        begin
          automatic cg g = new(v);
          g.sample(v[4:0]);
          `checkh(int'(g.get_inst_coverage()), 50);
        end
        x = {x[94:0], x[95] ^ x[93] ^ x[48] ^ x[46]} + 96'h3_0000_0001_0000_0005;
      end
      // The argument with a side effect is evaluated once per call
      `checkh(calls, 20);
    end
    // verilator lint_on WIDTHTRUNC

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
