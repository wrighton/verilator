// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

package p;
  event pq[$];
endpackage

class Cls;
  event y;
endclass

module sub;
  event sq[$];
endmodule

module t;
  Cls c;
  event mq[$];
  sub u_sub ();
  initial begin
    c = new;
    // Events popped from a queue of a module or package
    c.y = mq.pop_front();
    c.y = p::pq.pop_back();
    c.y = u_sub.sq.pop_front();
  end
endmodule
