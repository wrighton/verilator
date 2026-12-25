// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A nonblocking assignment evaluates the indexes of its target as the statement executes,
// and only updates the target later (IEEE 1800-2023 10.4.2)

interface Ifc;
  int a[5];
endinterface

module t;
  int arr[9];
  int arr2[4][4];
  bit [6:0] bits;
  int modk;
  struct {int f[5];} st;
  event ev;

  function automatic int next(ref int k);
    k = k + 1;
    return k - 1;
  endfunction

  // Test: side effects of the indexes are seen by the next statement
  task automatic indexes(int v);
    static int s[3];
    int j = 3;
    int k = 1;
    arr[k++] <= v;
    `checkd(k, 2);
    arr[++k] <= v + 1;
    `checkd(k, 3);
    arr[(k--)-1] <= v + 2;
    `checkd(k, 2);
    arr2[k++][j--] <= v + 3;
    `checkd(k, 3);
    `checkd(j, 2);
    bits[k++] <= 1;
    `checkd(k, 4);
    arr[next(k)] <= v + 4;
    `checkd(k, 5);
    s[(k++)-4] <= v + 5;
    `checkd(k, 6);
    repeat (2) arr[k++] <= v + 6;
    `checkd(k, 8);
    {arr[k++], modk} <= {v + 7, v + 8};
    `checkd(k, 9);
    st.f[(k--)-7] <= v + 11;
    `checkd(k, 8);
    st.f[(k++)-6] <= v;  // Overwritten
    st.f[2] <= v + 12;
    `checkd(k, 9);
    {>>{s[(k--)-7], s[0]}} <= {v + 9, v + 10};
    `checkd(k, 8);
    arr2[(j-=1)][0] <= v + 13;
    `checkd(j, 1);
    #1;
    `checkd(arr[1], v);
    `checkd(arr[3], v + 1);
    `checkd(arr[2], v + 2);
    `checkd(arr2[2][3], v + 3);
    `checkd(bits, 8);
    `checkd(arr[4], v + 4);
    `checkd(s[1], v + 5);
    `checkd(arr[6], v + 6);
    `checkd(arr[7], v + 6);
    `checkd(arr[8], v + 7);
    `checkd(modk, v + 8);
    `checkd(s[2], v + 9);
    `checkd(s[0], v + 10);
    `checkd(st.f[2], v + 12);
    `checkd(arr2[1][0], v + 13);
  endtask

  // Test: likewise in a static task, for a variable of the module
  task static indexStatic(int v);
    modk = 1;
    arr[modk++] <= v;
    `checkd(modk, 2);
  endtask

  // Test: likewise with an event control
  task automatic waiting(int v);
    int k = 5;
    arr[k++] <= @(ev) v;
    `checkd(k, 6);
  endtask

  // Test: likewise with a delay, also in a recursive task, a virtual method and a branch of a fork
  task automatic delayed(int n, int v);
    int k = n;
    repeat (2) arr[k++] <= #1 v + n;
    `checkd(k, n + 2);
    if (n > 1) delayed(n - 2, v);
  endtask
  class Cls;
    static int s[3];
    int m[3];
    virtual task delayed(int v);
      int k = 8;
      arr[k--] <= #1 v;
      `checkd(k, 7);
      fork
        arr2[1][k-7] <= #1 v + 1;
      join
      m[(k--)-6] <= #1 v + 2;
      `checkd(k, 6);
      m[k-6] <= v + 3;
    endtask
    static task delayedStatic(int v);
      int k = 1;
      s[k++] <= #1 v;
      `checkd(k, 2);
    endtask
  endclass

  // Test: targets reached through a handle that then changes, among others
  class Box;
    int a[5];
  endclass
  task automatic handles(Box h, int v);
    int k = 0;
    h.a[k++] <= v;
    arr[k++] <= v + 1;
    {h.a[k++], arr[7]} <= {v + 2, v + 3};
    `checkd(k, 3);
    h.a[k--] <= #1 v + 4;
    {arr[k--], h.a[4]} <= #1{v + 5, v + 6};
    `checkd(k, 1);
    h = null;
  endtask

  // Test: several calls in one process, of a task and of a function in one expression
  Ifc ifc ();
  task automatic called(virtual Ifc vif, int k, int v);
    vif.a[k++] <= v;
    vif.a[k++] <= #1 v + 1;
    `checkd(k % 2, 1);
    vif.a[0] <= v;
    v = 0;
    vif = null;
  endtask
  task automatic calledFork(int k, int v);
    fork
      arr[k] = v;
    join_any
  endtask
  function automatic int calledFunc(int k, int v);
    arr[k++] <= v;
    return k;
  endfunction

  initial begin
    static Cls cls = new;
    static Box box = new;
    for (int v = 10; v < 40; v += 10) begin
      indexes(v);
      indexStatic(v + 7);
      #1;
      `checkd(arr[1], v + 7);
      delayed(2, v);
      cls.delayed(v + 8);
      Cls::delayedStatic(v + 9);
      `checkd(arr[1], v + 7);
      #2;
      for (int i = 0; i < 4; ++i) `checkd(arr[i], v + (i & 2));
      `checkd(arr[8], v + 8);
      `checkd(arr2[1][0], v + 9);
      `checkd(cls.m[1], v + 10);
      `checkd(cls.m[0], v + 11);
      `checkd(Cls::s[1], v + 9);
      handles(box, v);
      #2;
      `checkd(box.a[0], v);
      `checkd(arr[1], v + 1);
      `checkd(box.a[2], v + 2);
      `checkd(arr[7], v + 3);
      `checkd(box.a[3], v + 4);
      `checkd(arr[2], v + 5);
      `checkd(box.a[4], v + 6);
      called(ifc, 1, v);
      called(ifc, 3, v + 2);
      `checkd(calledFunc(2, v + 4) + calledFunc(6, v + 5), 10);
      calledFork(3, v + 6);
      calledFork(4, v + 7);
      #2;
      `checkd(ifc.a[0], v + 2);
      for (int i = 0; i < 4; ++i) `checkd(ifc.a[i+1], v + i);
      `checkd(arr[2], v + 4);
      `checkd(arr[6], v + 5);
      `checkd(arr[3], v + 6);
      `checkd(arr[4], v + 7);
      waiting(v + 12);
      #1;
      `checkd(arr[5] == v + 12, 0);
      ->ev;
      #1;
      `checkd(arr[5], v + 12);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
