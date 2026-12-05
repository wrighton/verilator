// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef struct {
  rand bit [1:0] x;
  rand bit [4:0] y;
} s_t;

typedef struct packed {
  bit [2:0] hi;
  bit [4:0] lo;
} pk_t;

typedef struct {
  rand bit [2:0] p;
  rand bit [7:1] q;
} in_t;

typedef struct {
  rand in_t i;
  rand bit [5:0] c;
  rand pk_t pk;
  rand bit [64:0] wide;
  rand int signed si;
} big_t;

class Reporter;
  rand s_t s;
  s_t last;
  constraint c_same {s == last;}
endclass

class Neq;
  rand s_t s;
  s_t last;
  constraint c_diff {
    s != last;
    s.x == last.x;
  }
endclass

class RandRand;
  rand s_t s;
  rand s_t u;
  rand bit sel;
  constraint c {
    sel -> s == u;
    !sel -> s != u;
    !sel -> s.y == u.y;
  }
endclass

class NeqUnsat;
  rand s_t s;
  s_t last;
  constraint c {
    s != last;
    s.x == last.x;
    s.y == last.y;
  }
endclass

class Nested;
  rand big_t s;
  big_t last;
  constraint c {s == last;}
endclass

class Paths;
  rand s_t arr[3];
  s_t last;
  constraint c {
    foreach (arr[i]) i != 1 -> arr[i] == last;
    arr[1] != last;
  }
endclass

class Inline;
  rand s_t s;
  s_t last;
endclass

module t;
  int randomize_result;

  initial begin
    automatic Reporter obj = new;
    obj.last.x = 2;
    obj.last.y = 25;
    repeat (20) begin
      randomize_result = obj.randomize();
      `checkd(randomize_result, 1);
      `checkd(obj.s.x, 2);
      `checkd(obj.s.y, 25);
    end
  end

  initial begin
    automatic Neq obj = new;
    int seen[int];
    obj.last.x = 1;
    obj.last.y = 7;
    repeat (40) begin
      randomize_result = obj.randomize();
      `checkd(randomize_result, 1);
      `checkd(obj.s.x, 1);
      if (obj.s.y == 7) `stop;
      seen[int'(obj.s.y)] = 1;
    end
    if (seen.num() < 3) `stop;
  end

  initial begin
    automatic RandRand obj = new;
    int seen[int];
    automatic int nsel = 0;
    repeat (40) begin
      randomize_result = obj.randomize();
      `checkd(randomize_result, 1);
      if (obj.sel) begin
        `checkd(obj.s.x, obj.u.x);
        `checkd(obj.s.y, obj.u.y);
        ++nsel;
      end else begin
        if (obj.s.x == obj.u.x) `stop;
        `checkd(obj.s.y, obj.u.y);
      end
      seen[int'(obj.u.y)] = 1;
    end
    if (nsel == 0 || nsel == 40) `stop;
    if (seen.num() < 3) `stop;
    obj.u.x = 3;
    obj.u.y = 19;
    obj.u.rand_mode(0);
    repeat (10) begin
      randomize_result = obj.randomize() with {sel == 1;};
      `checkd(randomize_result, 1);
      `checkd(obj.s.x, 3);
      `checkd(obj.s.y, 19);
      `checkd(obj.u.y, 19);
    end
    obj.u.rand_mode(1);
    repeat (10) begin
      randomize_result = obj.randomize(s) with {sel == 1;};
      `checkd(randomize_result, 1);
      `checkd(obj.s.x, 3);
      `checkd(obj.s.y, 19);
    end
  end

  initial begin
    automatic NeqUnsat obj = new;
    randomize_result = obj.randomize();
    `checkd(randomize_result, 0);
  end

  initial begin
    automatic Nested obj = new;
    obj.last.i.p = 5;
    obj.last.i.q = 7'h4d;
    obj.last.c = 6'h2b;
    obj.last.pk = 8'h9a;
    obj.last.wide = {1'b1, 64'hdead_beef_0123_4567};
    obj.last.si = -12345;
    repeat (5) begin
      randomize_result = obj.randomize();
      `checkd(randomize_result, 1);
      `checkd(obj.s.i.p, 5);
      `checkh(obj.s.i.q, 7'h4d);
      `checkh(obj.s.c, 6'h2b);
      `checkh(obj.s.pk, 8'h9a);
      `checkh(obj.s.wide, {1'b1, 64'hdead_beef_0123_4567});
      `checkd(obj.s.si, -12345);
    end
  end

  initial begin
    automatic Paths obj = new;
    obj.last.x = 3;
    obj.last.y = 17;
    repeat (10) begin
      randomize_result = obj.randomize();
      `checkd(randomize_result, 1);
      `checkd(obj.arr[0].y, 17);
      `checkd(obj.arr[2].x, 3);
      if (obj.arr[1].x == 3 && obj.arr[1].y == 17) `stop;
    end
  end

  initial begin
    automatic Inline obj = new;
    obj.last.x = 1;
    obj.last.y = 30;
    repeat (10) begin
      randomize_result = obj.randomize() with {s == last;};
      `checkd(randomize_result, 1);
      `checkd(obj.s.x, 1);
      `checkd(obj.s.y, 30);
      randomize_result = obj.randomize() with {s != last; s.y == last.y;};
      `checkd(randomize_result, 1);
      if (obj.s.x == 1) `stop;
      `checkd(obj.s.y, 30);
    end
  end

  initial begin
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
