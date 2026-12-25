// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Arguments passed by reference to static subroutines refer to the variable passed by each call,
// with STATICREF turned off as one of the lint messages

package Pkg;
  int sum = 0;
  task addSum(ref int x);
    x = x + 1;
    sum = sum + x;
  endtask
endpackage

interface Ifc;
  int value;
  function void give(ref int x);
    x = value;
  endfunction
endinterface

module Sub (
    input bit clk
);
  int count = 0;
  task bump(ref int x);
    x = x + 10;
    count = count + 1;
  endtask
  task waitClk;
    @(posedge clk);
  endtask
  // The caller waits in another task, so the reference is still to its own variable
  task bumpAfter(ref int x, input int by);
    waitClk();
    x = x + by;
  endtask
endmodule

module t;
  typedef struct {
    int a;
    int b;
  } pair_t;
  class Cls;
    int value;
  endclass

  bit clk = 0;
  always #5 clk = ~clk;

  int seen;
  int plain;
  int plain2;
  string text;
  int queue[$];
  int array[3];
  int assoc[string];
  int dynamic[];
  pair_t pair;
  Cls obj;
  Cls objOld;

  Ifc ifc ();
  Sub sub1 (.clk);
  Sub sub2 (.clk);

  task writeInt(ref int x);
    x = x * 2 + 1;
  endtask
  // Writes the variable itself, so seen by its name before returning
  task writeSeen(ref int x);
    x = x + 1;
    seen = plain;
  endtask
  task writeString(ref string x);
    x = {x, "c"};
  endtask
  task writeQueue(ref int x[$]);
    x.push_back(x.size());
  endtask
  task writeArray(ref int x[3]);
    foreach (x[i]) x[i] = x[i] + i + 1;
  endtask
  task writeAssoc(ref int x[string]);
    x["b"] = x["a"] + 1;
  endtask
  task writeDynamic(ref int x[]);
    x = new[x.size() + 1] (x);
  endtask
  task writePair(ref pair_t x);
    x.b = x.a + 5;
  endtask
  // The handle, not only the object
  task writeHandle(ref Cls x);
    x.value = x.value + 1;
    x = new;
    x.value = 100;
  endtask

  // Reads the variable itself, so a write by its name
  function int readTwice(const ref int x);
    readTwice = x;
    plain = plain + 1;
    readTwice = readTwice * 100 + x;
  endfunction
  function int sumQueue(const ref int x[$]);
    sumQueue = 0;
    foreach (x[i]) sumQueue = sumQueue + x[i];
  endfunction
  function static int writeAndReturn(ref int x);
    x = x + 7;
    return x;
  endfunction
  // Both to one variable
  task writeBoth(ref int x, ref int y);
    x = 5;
    y = y + 1;
    x = x * 2;
  endtask

  // Passed on, and from one call to the next with a static variable
  task inner(ref int x);
    static int calls = 0;
    calls = calls + 1;
    x = x + calls;
  endtask
  task outer(ref int x, const ref int y);
    inner(x);
    writeInt(x);
    if (y != 0) x = x + y;
  endtask

  // Not ANSI, and with a default
  task oldStyle;
    ref int x;
    input int y;
    x = x - y;
  endtask
  task defaulted(ref int x = plain2);
    x = x + 1;
  endtask

  initial begin
    int local1;

    plain = 3;
    plain2 = 10;
    local1 = 20;
    writeInt(plain);
    `checkd(plain, 7);
    writeInt(plain2);
    `checkd(plain2, 21);
    writeSeen(plain);
    `checkd(plain, 8);
    `checkd(seen, 8);
    writeSeen(plain2);
    `checkd(plain2, 22);
    `checkd(seen, 8);
    writeInt(local1);
    `checkd(local1, 41);

    text = "ab";
    writeString(text);
    `checks(text, "abc");
    writeQueue(queue);
    writeQueue(queue);
    writeQueue(queue);
    `checkd(queue.size(), 3);
    `checkd(sumQueue(queue), 3);
    writeInt(queue[1]);
    `checkd(queue[1], 3);
    writeArray(array);
    writeArray(array);
    `checkd(array[0], 2);
    `checkd(array[2], 6);
    writeInt(array[1]);
    `checkd(array[1], 9);
    assoc["a"] = 4;
    writeAssoc(assoc);
    `checkd(assoc["b"], 5);
    writeDynamic(dynamic);
    writeDynamic(dynamic);
    `checkd(dynamic.size(), 2);
    pair.a = 1;
    writePair(pair);
    `checkd(pair.b, 6);
    writeInt(pair.a);
    `checkd(pair.a, 3);
    obj = new;
    objOld = obj;
    writeHandle(obj);
    `checkd(objOld.value, 1);
    `checkd(obj.value, 100);
    writeInt(objOld.value);
    `checkd(objOld.value, 3);

    plain = 7;
    plain2 = 21;
    `checkd(readTwice(plain), 708);
    `checkd(readTwice(plain2), 2121);
    `checkd(plain, 9);
    `checkd(writeAndReturn(plain), 16);
    `checkd(writeAndReturn(plain2), 28);
    `checkd(plain, 16);
    `checkd(plain2, 28);
    writeBoth(plain, plain);
    `checkd(plain, 12);
    writeBoth(plain, plain2);
    `checkd(plain, 10);
    `checkd(plain2, 29);

    plain = 1;
    plain2 = 2;
    outer(plain, plain2);  // (1 + 1) * 2 + 1 + 2
    `checkd(plain, 7);
    outer(plain2, plain);  // (2 + 2) * 2 + 1 + 7
    `checkd(plain2, 16);
    `checkd(plain, 7);
    oldStyle(plain, 3);
    oldStyle(plain2, 6);
    `checkd(plain, 4);
    `checkd(plain2, 10);
    defaulted();
    defaulted(plain);
    `checkd(plain, 5);
    `checkd(plain2, 11);

    Pkg::addSum(plain);
    Pkg::addSum(plain2);
    `checkd(plain, 6);
    `checkd(plain2, 12);
    `checkd(Pkg::sum, 18);
    ifc.value = 55;
    ifc.give(plain);
    `checkd(plain, 55);
    sub1.bump(plain);
    sub2.bump(plain);
    sub2.bump(plain2);
    `checkd(plain, 75);
    `checkd(plain2, 22);
    `checkd(sub1.count, 1);
    `checkd(sub2.count, 2);

    // Two calls at once
    fork
      sub1.bumpAfter(plain, 1);
      sub1.bumpAfter(plain2, 2);
    join
    `checkd(plain, 76);
    `checkd(plain2, 24);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
