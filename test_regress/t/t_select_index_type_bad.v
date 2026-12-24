// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  class Cls;
  endclass
  typedef struct {
    int a;
    int b;
  } struct_t;
  Cls obj;
  chandle handle;
  struct_t unp;
  int assoc[int];
  int dyn[];
  int que[$];
  string str;
  event ev;
  real r;
  int zero[5];
  int neg[-2:4];
  int pos[9:3];
  int two[2];
  bit clk;

  property prop(x);
    @(posedge clk) neg[x] == 0;
  endproperty
  sequence seq(x); zero[x] == 0; endsequence
  assert property (prop(str));
  assert property (@(posedge clk) seq(str));

  initial begin
    // Converted to an integer
    zero[r] = 1;
    two = neg[r+:2];
    two = pos[r-:2];
    // Not a number, whatever the bounds of the array
    zero[obj] = 1;
    neg[obj] = 1;
    pos[obj] = 1;
    zero[que] = 1;
    neg[que] = 1;
    zero[str] = 1;
    neg[str] = 1;
    pos[str] = 1;
    zero[ev] = 1;
    neg[ev] = 1;
    pos[ev] = 1;
    neg[null] = 1;
    zero[{}] = 1;
    neg[{}] = 1;
    zero[handle] = 1;
    neg[handle] = 1;
    zero[unp] = 1;
    neg[unp] = 1;
    zero[dyn] = 1;
    neg[dyn] = 1;
    zero[assoc] = 1;
    neg[assoc] = 1;
    two = zero[obj+:2];
    two = neg[str+:2];
    two = pos[ev-:2];
    que = {>>{neg with [str]}};
    {>>{neg with [ev]}} = que;
    que = {>>{neg with [str:2]}};
    two = neg[obj:-1];
    // Converted, so constant
    two = zero[0.6:1.6];
    que = {>>{zero with [0:1.6]}};
  end
endmodule
