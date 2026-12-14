// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

typedef class Node;

// A container of elements that hold it, so a 'with' clause can change it through 'item'
class Holder;
  Node q[$];
  Node aa[int];
endclass

class Node;
  Holder h;
  int v;
endclass

// Array methods whose 'with' clause changes the array by an assignment, through the 'with' item
// or to the array itself: each element is read only while the array has it (IEEE 1800-2023 7.12)
module t;
  localparam int N = 200;  // Elements, over several blocks of the queue's storage

  int q[$];
  int qone[$] = '{0};

  initial begin
    Holder hh;
    Node n;
    Node rn[$];
    Node nq[$];
    Node one[int];
    int r[$];
    hh = new;
    for (int i = 0; i < N; ++i) begin
      n = new;
      n.h = hh;
      n.v = i;
      hh.q.push_back(n);
      hh.aa[i] = n;
    end
    nq = '{hh.q[0]};
    one[0] = hh.q[0];
    // verilator lint_off ASSIGNEQEXPR
    // Sorted are the elements given a key that the queue still has
    hh.q.sort with ($size((item.h.q = nq)) * 0 - item.v);
    `checkd(hh.q.size(), 1);
    // Of the array itself
    for (int i = 0; i < N; ++i) q.push_back(i);
    r = q.find with ($size((q = qone)) * 0 + item >= 0);
    `checkd(r.size(), 1);
    // Of the associative array: the keys removed are not visited
    rn = hh.aa.find with (int'((item.h.aa = one) != one) + item.v >= 0);
    `checkd(rn.size(), 1);
    for (int i = 0; i < N; ++i) hh.aa[i] = n;
    rn = hh.aa.max with (int'((item.h.aa = one) != one) + item.v);
    `checkd(rn.size(), 1);
    // verilator lint_on ASSIGNEQEXPR
    // Break the cycles of handles, so no element is left unfreed
    hh.q.delete();
    hh.aa.delete();
    if (rn[0] != one[0]) `stop;

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
