// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

typedef struct {
  rand bit [3:0] a;
  rand bit b;
} s_t;

// A member of a queue or dynamic array element selected by the size the solve gives the array
class LastQueue;
  rand s_t st[$];
  constraint c_size {st.size() inside {[1 : 4]};}
  constraint c_last {st[st.size() - 1].b == 1'b1;}
endclass

class BeforeLastDyn;
  rand s_t sd[];
  constraint c_size {sd.size() inside {[2 : 5]};}
  constraint c_last {sd[sd.size() - 2].a == 4'd5;}
endclass

// Or by a random index
class RandIndex;
  rand s_t st[$];
  rand bit [1:0] i;
  constraint c_size {st.size() == 3;}
  constraint c_elem {st[i].b == 1'b1;}
endclass

// A state index is not
class StateIndex;
  rand s_t st[$];
  constraint c_size {st.size() == 2;}
  constraint c_elem {st[1].b == 1'b1;}
endclass

module t;
  initial begin
    automatic LastQueue q = new;
    automatic BeforeLastDyn d = new;
    automatic RandIndex r = new;
    automatic StateIndex s = new;
    void'(q.randomize());
    void'(d.randomize());
    void'(r.randomize());
    void'(s.randomize());
  end
endmodule
