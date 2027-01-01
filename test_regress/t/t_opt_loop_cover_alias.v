// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkh(gotv, expv) \
  do if ((gotv) !== (expv)) begin \
    $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); \
    `stop; \
  end while (0)

// An assignment a loop overwrites stays where another name may read the variable in the loop
module t;
  bit [70:0] x, y;
  bit [95:0] w;
  logic [31:0] v;
  // Both formals may name one variable
  task automatic copy(ref bit [70:0] dst, ref bit [70:0] src);
    dst = '1;
    for (int i = 0; i < 71; ++i) dst[i] = src[i];
  endtask
  task automatic copyw(ref bit [95:0] dst, ref bit [95:0] src);
    dst = '1;
    for (int i = 0; i < 96; ++i) dst[i] = src[i];
  endtask
  // Only the source is a ref formal, naming the variable written
  task automatic fill(ref bit [70:0] src);
    x = '1;
    for (int i = 0; i < 71; ++i) x[i] = src[i];
  endtask
  // The same for a const ref formal
  task automatic fillc(const ref logic [31:0] src);
    v = '1;
    for (int i = 0; i < 32; ++i) v[i] = src[i];
  endtask
  // The loop variable is a ref formal, naming a variable the loop writes
  int n;
  task automatic skip(ref int i);
    v = '1;
    for (i = 0; i < 32; i++) begin
      v[i] = 0;
      n = n + 1;
    end
  endtask
  initial begin
    x = '0;
    copy(x, x);
    `checkh(x, {71{1'b1}});
    x = '1;
    copy(x, x);
    `checkh(x, {71{1'b1}});
    x = '0;
    y = 71'h5a5a5;
    copy(x, y);
    `checkh(x, 71'h5a5a5);
    w = '0;
    copyw(w, w);
    `checkh(w, {96{1'b1}});
    x = '0;
    fill(x);
    `checkh(x, {71{1'b1}});
    v = 5;
    fillc(v);
    `checkh(v, '1);
    skip(n);
    `checkh(v, 32'haaaaaaaa);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
