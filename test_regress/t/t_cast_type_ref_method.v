// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Methods called on a cast to a type reference, type(expr)'(expr), and on members selected from
// a cast
module t;
  typedef int a_t[3];
  typedef struct {int arr[3];} in_t;
  typedef struct {
    in_t in;
    int arr[3];
    int m2[2][3];
    int qa[2][$];
  } s_t;
  a_t a = '{3, 1, 2};
  int d[] = '{2, 1, 3};
  s_t s = '{in: '{arr: '{6, 4, 5}}, arr: '{3, 2, 1}, m2: '{'{9, 7, 8}, '{3, 1, 2}}, qa: '{{}, {}}};

  initial begin
    // A method writing the cast writes a copy, as for a cast to a type name
    type(a)'(a).sort();
    `checkh(a[0], 3);
    `checkh(a[1], 1);
    `checkh(a[2], 2);
    type(d)'(d).reverse();
    `checkh(d.size(), 3);
    `checkh(d[0], 2);
    `checkh(d[1], 1);
    `checkh(d[2], 3);
    a_t'(a).rsort();
    `checkh(a[0], 3);
    `checkh(a[1], 1);
    `checkh(a[2], 2);
    // So does one writing a member, or an element of a member, selected from the cast
    type(s)'(s).arr.sort();
    `checkh(s.arr[0], 3);
    `checkh(s.arr[1], 2);
    `checkh(s.arr[2], 1);
    s_t'(s).arr.sort();
    `checkh(s.arr[0], 3);
    `checkh(s.arr[2], 1);
    type(s)'(s).in.arr.reverse();
    `checkh(s.in.arr[0], 6);
    `checkh(s.in.arr[1], 4);
    `checkh(s.in.arr[2], 5);
    s_t'(s).in.arr.sort() with (-item);
    `checkh(s.in.arr[0], 6);
    `checkh(s.in.arr[1], 4);
    `checkh(s.in.arr[2], 5);
    type(s)'(s).m2[1].sort();
    `checkh(s.m2[1][0], 3);
    `checkh(s.m2[1][1], 1);
    `checkh(s.m2[1][2], 2);
    s_t'(s).m2[0].rsort();
    `checkh(s.m2[0][0], 9);
    `checkh(s.m2[0][1], 7);
    `checkh(s.m2[0][2], 8);
    type(s)'(s).qa[0].push_back(7);
    `checkh(s.qa[0].size(), 0);
    s_t'(s).qa[1].push_back(7);
    `checkh(s.qa[1].size(), 0);
    // A method reading the cast
    `checkh(type(a)'(a).sum(), 6);
    `checkh(type(d)'(d).size(), 3);
    `checkh(type(s)'(s).arr.sum(), 6);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
