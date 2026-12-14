// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef class Node;

class Holder;
  Node q[$];
endclass

class Node;
  Holder h;
  int v;
endclass

// An assignment through the 'with' item of min and max, which may change the array
module t;
  initial begin
    Holder hh;
    Node n;
    Node rn[$];
    Node nq[$];
    // The result is unpredictable (IEEE 1800-2023 7.12), so only that it is at most one
    // element, and that the array shrank, is checked
    hh = new;
    for (int i = 0; i < 2000; ++i) begin
      n = new;
      n.h = hh;
      n.v = i % 97;
      hh.q.push_back(n);
    end
    nq = '{n};
    // The assignments in the clauses are what is tested
    // verilator lint_off ASSIGNEQEXPR
    rn = hh.q.min with ($size((item.h.q = nq)) * 0 + item.v);
    `checkh(rn.size() <= 1, 1'b1);
    `checkh(hh.q.size(), 1);
    // To a member of every element
    hh.q = '{};
    for (int i = 0; i < 5; ++i) begin
      n = new;
      n.v = i;
      hh.q.push_back(n);
    end
    rn = hh.q.max with ((item.v = 7) + 0);
    // verilator lint_on ASSIGNEQEXPR
    foreach (hh.q[i]) `checkh(hh.q[i].v, 7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
