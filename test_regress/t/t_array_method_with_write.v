// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Obj;
  int v;
  function Obj get(int i);
    v = i;
    return this;
  endfunction
  function int val(int a);
    return a;
  endfunction
endclass

class Box;
  int v;
  function new(int a);
    v = a;
  endfunction
endclass

module t;
  localparam int P = 2;
  typedef enum int {
    A = 10,
    B = 20,
    C = 30
  } en_t;
  int q[$];
  int r[$];
  int arr[4];
  int n;
  int k;
  int x;
  en_t e;
  int seed;
  int b;
  Obj objs[$];
  Obj o;
  Box bx;

  initial begin
    // The results of a 'with' clause with a side effect are unpredictable (IEEE 1800-2023 7.12),
    // so only the clause's writes are checked
    // Test: an assignment in a 'with' clause writes its variable
    q = '{30, 10, 20};
    n = 0;
    // verilator lint_off ASSIGNEQEXPR
    r = q.min with ((n = item));
    `checkh(n inside {30, 10, 20}, 1'b1);
    n = 1;
    k = q.sum with ((n += item));
    `checkh(n, 61);
    // Test: and when the method's result is not used
    n = 0;
    k = q.sum with ((n = item));
    k = 5;
    `checkh(n inside {30, 10, 20}, 1'b1);
    arr = '{0, 0, 0, 0};
    k = q.sum with ((arr[2] = item));
    k = 5;
    `checkh(arr[2] inside {30, 10, 20}, 1'b1);
    // Test: in a 'with' clause of the receiver or an argument of a built-in method
    n = 0;
    k = q.find with ((n = item) > 0).size();
    `checkh(n inside {30, 10, 20}, 1'b1);
    n = 0;
    q.push_back(q.sum with ((n = item)));
    `checkh(n inside {30, 10, 20}, 1'b1);
    `checkh(q.size(), 4);
    q = '{30, 10, 20};
    n = 0;
    q.push_back(1 + q.sum with ((n = item)));
    `checkh(n inside {30, 10, 20}, 1'b1);
    // Test: an assignment directly in an argument of a built-in or class method
    x = 0;
    q.push_back((x = 7));
    `checkh(x, 7);
    `checkh(q[$], 7);
    o = new;
    x = 0;
    q = '{30, 10, 20};
    r = q.max with (o.val((x = item)));
    `checkh(x inside {30, 10, 20}, 1'b1);
    // Test: and of a constructor, also resolved later
    x = 0;
    bx = new((x = 4));
    `checkh(x, 4);
    `checkh(bx.v, 4);
    // verilator lint_on ASSIGNEQEXPR
    // Test: an output argument of a system function in a 'with' clause is written
    q = '{30, 10, 20};
    x = 0;
    r = q.max with ($sscanf("7", "%d", x) * 0 + item);
    `checkh(x, 7);
    x = 0;
    k = q.find with ($sscanf("8", "%d", x) > 0).size();
    `checkh(x, 8);
    seed = 5;
    r = q.min with (item ^ $random(seed));
    `checkh(seed != 5, 1'b1);
    // Test: the destination of $cast in a 'with' clause is written, unless the cast fails
    q = '{10, 25, 30};
    b = 0;
    // The cast always succeeds; what is tested is that it writes 'b'
    // verilator lint_off CASTCONST
    k = q.sum() with ($cast(b, item));
    // verilator lint_on CASTCONST
    `checkh(b inside {10, 25, 30}, 1'b1);
    e = B;
    k = q.sum with (int'($cast(e, item)));
    `checkh(k, 2);
    `checkh(e inside {A, C}, 1'b1);
    // Test: a call written through reads its arguments and 'with' clause
    o = new;
    o.get(P).v = 5;
    `checkh(o.v, 5);
    objs.push_back(o);
    o = new;
    o.v = P;
    objs.push_back(o);
    objs.find_first with (item.v == P)[0].v = 7;
    `checkh(objs[1].v, 7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
