// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A member of a rand unpacked struct declared without rand or randc is not a random variable
// (IEEE 1800-2023 18.4): a constraint naming it reads its value

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef struct {
  rand bit [6:0] a;
  bit [6:0] b;
} st_t;

typedef struct {
  rand st_t in;
  st_t plain;
  rand bit [6:0] c;
} nest_t;

class Member;
  rand st_t s;
  constraint c {s.a > s.b;}
endclass

// Constraining the member to another value than it has fails
class Fixed;
  rand st_t s;
  constraint c {
    s.b == 7'd5;
    s.a > s.b;
  }
endclass

// The member of an element at a random index is read from the values of the elements, which
// randomize() keeps, as another class using the struct type does
class AtIndex;
  rand st_t arr[3];
  rand bit [1:0] i;
  constraint c {arr[i].b == 7'd7;}
endclass

class AtIndexLarge;
  rand st_t arr[1024];
  rand bit [9:0] i;
  constraint c {arr[i].b == 7'd7;}
endclass

class AtIndexQueue;
  rand st_t q[$];
  rand bit [1:0] i;
  constraint c {
    int'(i) < q.size();
    q[i].b == 7'd7;
    q[i].a > q[i].b;
  }
endclass

// A constraint naming only the member: the rand members of the struct are still solved
class OnlyState;
  rand st_t s;
  rand nest_t n;
  constraint c {
    s.b < 7'd50;
    n.plain.b < 7'd50;
  }
endclass

// Elements of an array, a rand struct member, and a rand member of a member without rand
class Nested;
  rand st_t arr[3];
  rand nest_t n;
  constraint c {
    foreach (arr[i]) arr[i].a > arr[i].b;
    n.in.a > n.in.b;
    n.c > n.plain.a;
  }
endclass

module t;
  initial begin
    automatic Member m = new;
    automatic Fixed f = new;
    automatic Nested n = new;
    automatic OnlyState os = new;
    automatic AtIndex ai = new;
    automatic AtIndexLarge ail = new;
    automatic AtIndexQueue aiq = new;
    int sa_seen[int];
    int nc_seen[int];
    int randomize_result;
    m.s.b = 7'd100;
    repeat (20) begin
      randomize_result = m.randomize();
      `checkd(randomize_result, 1);
      `checkd(m.s.b, 7'd100);
      `checkd(m.s.a > 7'd100, 1);
    end
    f.s.b = 7'd9;
    randomize_result = f.randomize();
    `checkd(randomize_result, 0);
    `checkd(f.s.b, 7'd9);
    f.s.b = 7'd5;
    randomize_result = f.randomize();
    `checkd(randomize_result, 1);
    `checkd(f.s.a > 7'd5, 1);
    foreach (n.arr[i]) n.arr[i].b = 7'd50 + 7'(i);
    n.n.in.b = 7'd20;
    n.n.plain.a = 7'd30;
    n.n.plain.b = 7'd31;
    repeat (20) begin
      randomize_result = n.randomize();
      `checkd(randomize_result, 1);
      foreach (n.arr[i]) begin
        `checkd(n.arr[i].b, 7'd50 + 7'(i));
        `checkd(n.arr[i].a > n.arr[i].b, 1);
      end
      `checkd(n.n.in.b, 7'd20);
      `checkd(n.n.in.a > 7'd20, 1);
      `checkd(n.n.plain.a, 7'd30);
      `checkd(n.n.plain.b, 7'd31);
      `checkd(n.n.c > 7'd30, 1);
    end
    ai.arr[0].b = 7'd1;
    ai.arr[1].b = 7'd7;
    ai.arr[2].b = 7'd2;
    m.s.b = 7'd100;
    // No element has the value
    randomize_result = ail.randomize();
    `checkd(randomize_result, 0);
    ail.arr[1000].b = 7'd7;
    randomize_result = ail.randomize();
    `checkd(randomize_result, 1);
    `checkd(ail.i, 10'd1000);
    `checkd(ail.arr[1000].b, 7'd7);
    `checkd(ail.arr[999].b, 7'd0);
    aiq.q = '{'{a: 7'd0, b: 7'd3}, '{a: 7'd0, b: 7'd7}, '{a: 7'd0, b: 7'd9}};
    repeat (20) begin
      randomize_result = aiq.randomize();
      `checkd(randomize_result, 1);
      `checkd(aiq.i, 2'd1);
      `checkd(aiq.q[1].b, 7'd7);
      `checkd(aiq.q[1].a > 7'd7, 1);
      `checkd(aiq.q[2].b, 7'd9);
      randomize_result = ai.randomize();
      `checkd(randomize_result, 1);
      `checkd(ai.i, 2'd1);
      `checkd(ai.arr[0].b, 7'd1);
      `checkd(ai.arr[1].b, 7'd7);
      `checkd(ai.arr[2].b, 7'd2);
      randomize_result = m.randomize();
      `checkd(randomize_result, 1);
      `checkd(m.s.b, 7'd100);
      `checkd(m.s.a > 7'd100, 1);
    end
    os.s.b = 7'd7;
    os.n.plain.b = 7'd8;
    repeat (20) begin
      randomize_result = os.randomize();
      `checkd(randomize_result, 1);
      `checkd(os.s.b, 7'd7);
      `checkd(os.n.plain.b, 7'd8);
      sa_seen[int'(os.s.a)] = 1;
      nc_seen[int'(os.n.c)] = 1;
    end
    `checkd(sa_seen.num() > 1, 1);
    `checkd(nc_seen.num() > 1, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
