// DESCRIPTION: Verilator: Verilog Test module
//
// Test inline pre/post increment/decrement operators, including
// inside logical operators (&&, ||) with short-circuit semantics.
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  integer a, b, c;
  reg cond;
  int side;

  // Method calls are linked late, so their arguments are only linked after V3LinkInc
  class Sink;
    int got;
    function void set(int v);
      got = v;
    endfunction
  endclass
  Sink sink;

  // Lvalues with ++/-- in their indices
  typedef struct {int v;} s_t;
  class Holder;
    int m[4];
  endclass
  Holder holder;
  int idx;
  int arr4[4];
  logic [7:0] bits8;
  s_t sarr[3];
  int arr2d[3][2];

  // ++/-- in static variable initializers, which run in an unspecified order
  int sinit;
  class StaticInit;
    static int s = sinit++;
    int m = sinit++;
  endclass
  StaticInit staticInit;
  function int fStaticInit();
    static int s = sinit++;
    return s;
  endfunction
  function automatic int faStaticInit();
    static int s = sinit++;
    return s;
  endfunction

  // ++/-- in default argument values
  int dflt;
  class DefaultArg;
    function int m(int v = dflt++);
      return v;
    endfunction
    static function int s(int v = --dflt);
      return v;
    endfunction
  endclass
  DefaultArg defaultArg;
  function int fDefaultArg(int v = dflt--);
    return v;
  endfunction
  function automatic int faDefaultArg(int v = ++dflt);
    return v;
  endfunction

  // Recursion while the temporary holding the result of n-- is still live
  function automatic int sum(int n);
    return n == 0 ? 0 : n-- + sum(n);
  endfunction

  // Impure (side-effecting) function for use as a short-circuit LHS
  function automatic int bump();
    side = side + 1;
    return 1;
  endfunction
  function automatic int postSide();
    return side++;
  endfunction

  // ++/-- in && / || inside a function/task exercises the function-local temp
  function automatic int f_and(int x);
    if (x > 0 && x++ < 100) ;
    return x;
  endfunction
  function automatic int f_or(int x);
    if (x > 0 || x++ < 100) ;
    return x;
  endfunction
  // LHS reads the gated variable; must see the pre-increment value exactly once
  function automatic int f_single(int x);
    int taken = 0;
    if (x == 4 && x++ < 100) taken = 1;
    return taken * 1000 + x;
  endfunction

  initial begin
    // ---- Basic post/pre increment/decrement ----
    a = 5;  b = a++;        `checkh(b, 5);  `checkh(a, 6);
    a = 5;  b = ++a;        `checkh(a, 6);  `checkh(b, 6);
    a = 10;  b = 5;  b = a++ + b; `checkh(b, 15); `checkh(a, 11);
    a = 10;  b = 5;  b = ++a + b; `checkh(b, 16); `checkh(a, 11);
    a = 7;  b = a++ * 2;      `checkh(b, 14);  `checkh(a, 8);
    a = 7;  b = ++a * 2;      `checkh(b, 16);  `checkh(a, 8);
    a = 3;  b = 4;  c = a++ + b++; `checkh(c, 7);  `checkh(a, 4); `checkh(b, 5);
    a = 3;  b = 4;  c = ++a + ++b; `checkh(c, 9);  `checkh(a, 4); `checkh(b, 5);
    a = 10;  b = 3;  c = a++ - b--; `checkh(c, 7);  `checkh(a, 11); `checkh(b, 2);
    a = 5;  b = 5;  b = a--;    `checkh(b, 5);  `checkh(a, 4);
    a = 5;  b = --a;          `checkh(b, 4);  `checkh(a, 4);

    // ---- Post-inc in shift (5 << 5 = 160) ----
    a = 5;  b = 5;  b = b << a++; `checkh(b, 160); `checkh(a, 6);

    // ---- Post-inc in paren expr ----
    a = 2;  b = (a++ + 1) * 3;    `checkh(b, 9);  `checkh(a, 3);

    // ---- Post-inc in while with && (constant) ----
    a = 0;  while (1 && a++ < 3) begin end `checkh(a, 4);

    // ---- Post-inc in while with && (variable cond, non-short-circuit) ----
    cond = 1;  a = 0;  while (cond && a++ < 3) begin end `checkh(a, 4);

    // ---- Post-inc in while with && (variable cond, short-circuit) ----
    cond = 0;  a = 0;  while (cond && a++ < 3) begin end `checkh(a, 0);

    // ---- Post-inc in while with || ----
    a = 0;  while (0 || a++ < 3) begin end `checkh(a, 4);

    // ---- && short-circuit ----
    a = 0;  if (0 && a++ < 3) begin end   `checkh(a, 0);

    // ---- && non-short-circuit ----
    a = 0;  if (1 && a++ < 5) begin end   `checkh(a, 1);

    // ---- || non-short-circuit ----
    a = 0;  if (0 || a++ < 5) begin end   `checkh(a, 1);

    // ---- || short-circuit ----
    a = 0;  if (1 || a++ < 5) begin end   `checkh(a, 0);

    // ---- Pre-inc with && ----
    a = 0;  if (1 && ++a < 5) begin end   `checkh(a, 1);

    // ---- Pre-inc short-circuit ----
    a = 0;  if (0 && ++a < 5) begin end   `checkh(a, 0);

    // ---- Pre-inc with || ----
    a = 0;  if (0 || ++a < 5) begin end   `checkh(a, 1);
    a = 0;  if (1 || ++a < 5) begin end   `checkh(a, 0);

    // ---- Nested && chain ----
    a = 0;  if (1 && 1 && a++ < 5) begin end `checkh(a, 1);

    // ---- Post-dec with && ----
    a = 5;  if (1 && a-- > 0) begin end   `checkh(a, 4);

    // ---- Pre-dec with && short-circuit ----
    a = 5;  if (0 && --a > 0) begin end   `checkh(a, 5);

    // ---- Post-dec with || ----
    a = 5;  if (0 || a-- > 0) begin end   `checkh(a, 4);
    a = 5;  if (1 || a-- > 0) begin end   `checkh(a, 5);

    // ---- Pre-dec with || ----
    a = 5;  if (0 || --a > 0) begin end   `checkh(a, 4);

    // ---- Multiple increments in && chain ----
    a = 0;  b = 0;
    if (1 && a++ < 5 && b++ < 5) begin end
    `checkh(a, 1);  `checkh(b, 1);

    // ---- Post-inc on left side of && ----
    a = 0;  if (a++ < 5 && 1) begin end   `checkh(a, 1);

    // ---- Post-inc on left side of || ----
    a = 0;  if (a++ < 5 || 0) begin end   `checkh(a, 1);

    // ---- Pre-inc on left side of || ----
    a = 0;  if (++a < 5 || 0) begin end   `checkh(a, 1);

    // ---- Mixed && and || with post-inc ----
    a = 0;  b = 0;
    if (1 && a++ < 5 || b++ < 5) begin end
    `checkh(a, 1);  `checkh(b, 0);

    a = 0;  b = 0;
    if (0 && a++ < 5 || b++ < 5) begin end
    `checkh(a, 0);  `checkh(b, 1);

    // ---- Deep nesting (3 levels &&) ----
    a = 0;  b = 0;  c = 0;
    if (1 && 1 && a++ < 5 && b++ < 5 && c++ < 5) begin end
    `checkh(a, 1);  `checkh(b, 1);  `checkh(c, 1);

    a = 0;  b = 0;  c = 0;
    if (1 && 0 && a++ < 5 && b++ < 5 && c++ < 5) begin end
    `checkh(a, 0);  `checkh(b, 0);  `checkh(c, 0);

    // ---- LHS reads variable that gated RHS ++/-- writes (single-eval) ----
    a = 4;  if (a == 4 && a++ < 10) begin end  `checkh(a, 5);
    a = 6;  if (a == 4 && a++ < 10) begin end  `checkh(a, 6);
    a = 0;  if (a < 1  && a++ < 5)  begin end  `checkh(a, 1);
    a = 5;  if (a > 0  && a-- > 0)  begin end  `checkh(a, 4);
    a = 4;  if (a == 4 && ++a < 10) begin end  `checkh(a, 5);

    // ---- || mirror: LHS reads variable that gated RHS modifies ----
    a = 4;  if (a != 4 || a++ < 10) begin end  `checkh(a, 5);
    a = 6;  if (a != 4 || a++ < 10) begin end  `checkh(a, 6);

    // ---- Nested gate: inner && with non-const LHS inside an outer gate ----
    a = 4;  if (a == 4 && (a < 10 && a++ < 20)) begin end  `checkh(a, 5);
    a = 20;  if (a == 20 && (a < 10 && a++ < 30)) begin end `checkh(a, 20);
    a = 0;  if (a == 4 && (a < 10 && a++ < 20)) begin end  `checkh(a, 0);

    // ---- Constant LHS of && / || ----
    a = 4;  if (0 && a++ < 10) begin end  `checkh(a, 4);
    a = 4;  if (1 || a-- < 10) begin end  `checkh(a, 4);

    // ---- ?: evaluates only the selected branch ----
    a = 1;  b = 5;  c = (a > 0) ? a++ : --b;  `checkh(c, 1);  `checkh(a, 2);  `checkh(b, 5);
    a = 0;  b = 5;  c = (a > 0) ? a++ : --b;  `checkh(c, 4);  `checkh(a, 0);  `checkh(b, 4);
    a = 0;  b = 5;  c = (a++ > 0) ? a++ + 10 : b-- + 20;
    `checkh(c, 25);  `checkh(a, 1);  `checkh(b, 4);

    // ---- ?: nested in && ----
    a = 1;  b = 5;  if (a == 1 && ((a > 0 ? a++ : --b) > 0)) begin end
    `checkh(a, 2);  `checkh(b, 5);

    // ---- -> with true antecedent ----
    a = 1;  b = 5;  if ((a > 0) -> (++b > 0)) c = 1; else c = 0;  `checkh(c, 1);  `checkh(b, 6);

    // ---- ++/-- in && / || inside a function (function-local temp) ----
    `checkh(f_and(5), 6);    // 5>0 true, post-inc runs -> 6
    `checkh(f_and(0), 0);    // 0>0 false, short-circuit -> unchanged
    `checkh(f_or(5), 5);    // 5>0 true, short-circuit -> unchanged
    `checkh(f_or(0), 1);    // 0>0 false, post-inc runs -> 1
    `checkh(f_single(4), 1005); // 4==4 (once) && 4<100 -> taken=1, x=5
    `checkh(f_single(6), 6);  // 6==4 false, short-circuit -> taken=0, x=6

    // ---- ++/-- in a recursive function ----
    `checkh(sum(4), 10);

    // ---- ++/-- in an lvalue index is evaluated once ----
    idx = 0;  arr4 = '{0, 0, 0, 0};  arr4[idx++] = 5;  `checkh(idx, 1);  `checkh(arr4[0], 5);
    idx = 2;  bits8 = 0;  bits8[idx++ +: 2] = 2'b11;  `checkh(idx, 3);  `checkh(bits8, 8'h0c);
    idx = 1;  sarr[idx++].v = 7;  `checkh(idx, 2);  `checkh(sarr[1].v, 7);
    idx = 2;  arr2d = '{'{0, 0}, '{0, 0}, '{0, 0}};  arr2d[idx++][1] += 3;
    `checkh(idx, 3);  `checkh(arr2d[2][1], 3);
    idx = 0;  arr4[idx++] <= 9;  `checkh(idx, 1);
    idx = 0;  arr4[0] = 1;  bits8 = 8'hff;  {arr4[idx++], bits8} += 1;
    `checkh(idx, 1);  `checkh(arr4[0], 2);  `checkh(bits8, 8'h00);
    // Nested in the operand of ++/--
    side = 0;  arr2d = '{'{0, 0}, '{0, 0}, '{0, 0}};  arr2d[postSide() + 1][postSide()]++;
    `checkh(side, 2);  `checkh(arr2d[1][1], 1);
    side = 0;  arr4[1] = 4;  b = arr4[bump()]++;
    `checkh(side, 1);  `checkh(b, 4);  `checkh(arr4[1], 5);
    idx = 1;  arr4[1] = 10;  b = arr4[idx++]++;
    `checkh(idx, 2);  `checkh(b, 10);  `checkh(arr4[1], 11);
    holder = new;  idx = 0;  holder.m[idx++]++;  `checkh(idx, 1);  `checkh(holder.m[0], 1);
    idx = 0;  b = holder.m[idx++]++;  `checkh(idx, 1);  `checkh(b, 1);  `checkh(holder.m[0], 2);

    // ---- ++/-- in an intra-assignment delay ----
    // verilator lint_off ZERODLY
    idx = 0;  b = 1;  arr4[idx++] = #(b++) 5;
    `checkh(idx, 1);  `checkh(b, 2);  `checkh(arr4[0], 5);
    arr4[idx++] <= #(b--) 6;  `checkh(idx, 2);  `checkh(b, 1);
    // verilator lint_on ZERODLY
    #3;  `checkh(arr4[1], 6);

    // ---- ++/-- in a method call argument ----
    sink = new;
    a = 7;  sink.set(a++);  `checkh(sink.got, 7);  `checkh(a, 8);
    a = 7;  sink.set(--a);  `checkh(sink.got, 6);  `checkh(a, 6);

    // ---- ++/-- in static variable initializers ----
    a = StaticInit::s + fStaticInit() + faStaticInit();  `checkh(a, 3);  `checkh(sinit, 3);
    staticInit = new;  `checkh(staticInit.m, 3);  `checkh(sinit, 4);

    // ---- ++/-- in default argument values ----
    dflt = 5;
    a = fDefaultArg();  `checkh(a, 5);  `checkh(dflt, 4);
    a = fDefaultArg(9);  `checkh(a, 9);  `checkh(dflt, 4);
    a = faDefaultArg();  `checkh(a, 5);  `checkh(dflt, 5);
    defaultArg = new;
    a = defaultArg.m();  `checkh(a, 5);  `checkh(dflt, 6);
    a = DefaultArg::s();  `checkh(a, 5);  `checkh(dflt, 5);

    // ---- Impure (side-effecting) LHS must be evaluated exactly once ----
    side = 0;  a = 0;  if (bump() > 0 && a++ < 5) begin end  `checkh(side, 1);  `checkh(a, 1);
    side = 0;  a = 0;  if (bump() < 0 && a++ < 5) begin end  `checkh(side, 1);  `checkh(a, 0);

    // ---- ++/-- on LHS, side-effecting function on opposite (RHS) side ----
    side = 0;  a = 0;  if (a++ < 5 && bump() > 0) begin end  `checkh(a, 1);  `checkh(side, 1);
    side = 0;  a = 0;  if (a++ > 5 && bump() > 0) begin end  `checkh(a, 1);  `checkh(side, 0);
    side = 0;  a = 0;  if (a++ > 5 || bump() > 0) begin end  `checkh(a, 1);  `checkh(side, 1);
    side = 0;  a = 0;  if (a++ < 5 || bump() > 0) begin end  `checkh(a, 1);  `checkh(side, 0);

    $write("*-* All Finished *-*\n");
    $finish;
  end

  // An associative array's key with a side effect, written by ++/-- or a compound assignment,
  // is cast to the key type as for '=' (IEEE 1800-2023 7.8.4), its calls evaluated once, in order
  int keyCalls;
  function automatic bit [7:0] key8(bit [7:0] x);
    ++keyCalls;
    return x + 8'd253;
  endfunction
  function automatic bit [7:0] keyOrder(bit [7:0] x);
    keyCalls = keyCalls * 10 + int'(x);
    return x;
  endfunction
  // verilator lint_off WIDTHEXPAND
  // verilator lint_off WIDTHTRUNC
  initial begin
    int c[int];
    int c2[int][int];
    int q[$];
    int fixed[4];
    bit [7:0] u;
    u = 8'd2;
    keyCalls = 0;
    c[key8(2) + u] = 5;
    c[key8(2) + u] += 1;
    c[key8(2) + u]++;
    ++c[key8(2) + u];
    `checkh(c.num(), 1);
    `checkh(c[257], 8);
    `checkh(keyCalls, 4);
    keyCalls = 0;
    c[keyOrder(1) + keyOrder(2)] += 1;
    `checkh(keyCalls, 12);
    `checkh(c[3], 1);
    keyCalls = 0;
    c2[key8(4)][key8(2) + u]++;
    `checkh(c2[1][257], 1);
    `checkh(keyCalls, 2);
    q = '{0, 0, 0};
    keyCalls = 0;
    q[key8(4) + u - 8'd3] += 2;
    `checkh(q[0], 2);
    fixed = '{0, 0, 0, 0};
    fixed[key8(4) + u]++;
    `checkh(fixed[3], 1);
    // Through division, modulus and power, which have no side effect of their own either
    c.delete();
    keyCalls = 0;
    c[(key8(2) + u) / 8'd1] += 1;
    c[(key8(2) + u) % 8'd255] += 1;
    c[(key8(2) + u) ** 8'd1] += 1;
    `checkh(c[257], 2);
    `checkh(c[2], 1);
    `checkh(c.num(), 2);
    `checkh(keyCalls, 3);
  end
  // A key that is itself a call, also narrower than an integer, is evaluated once
  function automatic byte keyByte(int x);
    ++keyCalls;
    return byte'(x);
  endfunction
  initial begin
    int c[int];
    int sum;
    #1;
    keyCalls = 0;
    c[1] = 4;
    ++c[keyByte(3) % 2];
    `checkh(c[1], 5);
    `checkh(keyCalls, 1);
    c.delete();
    repeat (50) c[$urandom_range(3, 0) + 0] += 1;
    sum = 0;
    foreach (c[k]) sum += c[k];
    `checkh(sum, 50);
    // Under a unary operator, and as the condition of '?:' with unsized arms
    c.delete();
    keyCalls = 0;
    c[-keyByte(2)] += 1;
    c[~keyByte(2)] += 1;
    c[keyByte(3) ? 1 : 2] += 1;
    `checkh(c[-2], 1);
    `checkh(c[-3], 1);
    `checkh(c[1], 1);
    `checkh(c.num(), 3);
    `checkh(keyCalls, 3);
    // The value assigned changing a variable the key reads, one key is read and written
    begin
      bit [7:0] uu;
      c.delete();
      uu = 2;
      c[257] = 10;
      c[key8(2) + uu] += uu++;
      `checkh(c[257], 12);
      `checkh(c.num(), 1);
    end
  end
  // Each part of an index that may change is evaluated once: a read of the target, a cast of
  // a side effect, a call writing the index's variable, a random draw, and an object a call
  // returns
  class IdxHolder;
    int a[4];
  endclass
  IdxHolder idxHolder = new;
  int gets;
  int hidx;
  function automatic IdxHolder getHolder();
    ++gets;
    return idxHolder;
  endfunction
  function automatic int setIdx();
    hidx = 1;
    return 2;
  endfunction
  function automatic int zero();
    ++keyCalls;
    return 0;
  endfunction
  initial begin
    int a[4];
    int q[$];
    int c[int];
    int x;
    bit sel;
    bit [7:0] u;
    #2;
    a = '{0, 5, 30, 40};
    keyCalls = 0;
    x = ++a[a[0] + zero()];
    `checkh(x, 1);
    `checkh(a[1], 5);
    `checkh(keyCalls, 1);
    a = '{0, 5, 30, 40};
    x = ++a[a[0]];
    `checkh(x, 1);
    a = '{10, 10, 10, 10};
    hidx = 0;
    a[int'(hidx++)] += 3;
    `checkh(a[0], 13);
    `checkh(hidx, 1);
    a = '{10, 20, 30, 40};
    q = '{1, 9};
    a[zero() + q[0]] += q.pop_front() + 2;
    `checkh(a[1], 23);
    a = '{10, 20, 30, 40};
    hidx = 0;
    a[zero() + hidx] += setIdx();
    `checkh(a[0], 12);
    `checkh(a[1], 20);
    sel = 1;
    u = 2;
    c[257] = 10;
    keyCalls = 0;
    c[(sel ? key8(2) + u : 8'd0) + 32'd0] += 3;
    `checkh(c[257], 13);
    `checkh(c.num(), 1);
    idxHolder.a = '{1, 2, 3, 4};
    hidx = 0;
    gets = 0;
    x = getHolder().a[hidx++]++;
    `checkh(x, 1);
    `checkh(idxHolder.a[0], 2);
    `checkh(gets, 1);
    a = '{0, 0, 0, 0};
    repeat (40) a[$urandom % 4] += 1;
    `checkh(a[0] + a[1] + a[2] + a[3], 40);
  end
  // A call in an arm of '?:' writing its condition's variable: one element read and written
  int armCond;
  function automatic int armClear();
    armCond = 0;
    return 2;
  endfunction
  function automatic int armSet();
    armCond = 1;
    return 5;
  endfunction
  initial begin
    int a[8];
    int x;
    #3;
    a = '{default: 0};
    armCond = 1;
    a[armCond ? armClear() : 3] += 10;
    `checkh(a[2], 10);
    `checkh(a[3], 0);
    a = '{default: 0};
    armCond = 1;
    a[armCond ? armClear() : 3]++;
    `checkh(a[2], 1);
    `checkh(a[3], 0);
    a = '{default: 0};
    armCond = 0;
    a[armCond ? 3 : armSet()] += 7;
    `checkh(a[5], 7);
    `checkh(a[3], 0);
    a = '{default: 0};
    armCond = 1;
    x = ++a[armCond ? armClear() : 3];
    `checkh(x, 1);
    `checkh(a[3], 0);
    a = '{default: 0};
    armCond = 1;
    a[(armCond ? armClear() : 3) + 1] -= 1;
    `checkh(a[3], -1);
    `checkh(a[4], 0);
    a = '{default: 0};
    armCond = 1;
    a[armCond ? (armCond ? armClear() : 6) : 3] += 1;
    `checkh(a[2], 1);
    `checkh(a[6], 0);
  end
  // IEEE does not order the parts of a target, so where the effect of one part changes what another
  // reads, the element written is that '=' writes, and the one read
  int placeIdx;
  int placeCalls;
  bit placeKeys[int] = '{1: 1'b1};
  bit placeOne = 1;
  function automatic int placeCall();
    ++placeCalls;
    ++placeIdx;
    return 1;
  endfunction
  function automatic int placeRead();
    return placeIdx;
  endfunction
  int placeQueue[$];
  function automatic int placePush();
    ++placeCalls;
    placeQueue.push_back(0);
    return 1;
  endfunction
  initial begin
    int n[4][4];
    int h[8];
    int q[$];
    int x;
    #4;
`define PLACE(stmt, written, value) \
    foreach (n[i, j]) n[i][j] = 10 * i + j; \
    foreach (h[i]) h[i] = 10 * i; \
    q = '{2, 3, 1}; \
    placeIdx = 1; \
    placeCalls = 0; \
    stmt; \
    `checkh(written, value); \
    `checkh(placeCalls, 1); \
    x = 0; \
    foreach (n[i, j]) if (n[i][j] != 10 * i + j) ++x; \
    foreach (h[i]) if (h[i] != 10 * i) ++x; \
    `checkh(x, 1);
    `PLACE(n[placeIdx][placeCall()] = 7, n[2][1], 7)
    `PLACE(n[placeIdx][placeCall()] += 7, n[2][1], 28)
    `PLACE(n[placeIdx][placeCall()] <<= 1, n[2][1], 42)
    `PLACE(n[placeIdx][placeCall()]++, n[2][1], 22)
    `PLACE(--n[placeIdx][placeCall()], n[2][1], 20)
    `PLACE(q[0] = ++n[placeIdx][placeCall()], n[2][1], 22)
    `PLACE(q[0] = n[placeIdx][placeCall()]--, n[2][1], 20)
    `PLACE(n[placeCall()][placeIdx] += 7, n[1][2], 19)
    `PLACE(h[placeIdx + placeCall()] += 7, h[3], 37)
    `PLACE(h[placeIdx + placeCall()]++, h[3], 31)
    // Functions are called in order, before what is read in place, as a built-in method
    `PLACE(h[placeRead() + placeCall()] += 7, h[2], 27)
    `PLACE(h[placeQueue.size() + placePush()]++, h[2], 21)
    `PLACE(h[int'(3'(placeIdx)) + placeCall()] += 7, h[3], 37)
    `PLACE(h[(placeKeys.exists(placeCall()) & placeOne) ? placeRead() : 0] += 7, h[2], 27)
    `PLACE(h[placeIdx] += placeCall(), h[2], 21)
    // The value changes what the index reads
    `PLACE(h[q[0]] += q.pop_front() + placeCall(), h[3], 33)
    `PLACE(h[q[0]] += (placeIdx == 1 ? q.pop_front() : 0) - 8'd4 + placeCall(), h[3], 29)
    `PLACE(h[placeRead()] += placeCall(), h[2], 21)
    `PLACE(h[q[0] + q.pop_front()] += placeCall(), h[4], 41)
  end
  // verilator lint_on WIDTHTRUNC
  // verilator lint_on WIDTHEXPAND

  // A method with a wider argument under a cast, which has no width warnings
  initial begin
    int m[4];
    int c[int];
    string str;
    bit [47:0] key;
    c[5] = 0;
    str = "ab";
    key = 48'd5;
    m = '{0, 0, 0, 0};
    m[2'(c.exists(key & 7))]++;
    `checkh(m[1], 1);
    m[2'(c.exists(key) - 1)] += 3;
    `checkh(m[0], 3);
    ++m[int'(2'(str.getc(key - 5)))];
    `checkh(m[1], 2);
  end
endmodule
