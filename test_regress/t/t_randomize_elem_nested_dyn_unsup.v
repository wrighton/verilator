// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Elem;
  rand bit [7:0] dv[];
  rand bit [7:0] dq[$];
  rand bit [7:0] da[int];
  rand bit [7:0] fd[2][];
  function new();
    dv = new[3];
  endfunction
endclass

class Grid;
  rand Elem m[2][2];
  constraint c_dv {foreach (m[i, j]) foreach (m[i][j].dv[k]) m[i][j].dv[k] == 8'(k + 1);}
  constraint c_dq {m[1][0].dq[0] == 8'd2;}
  constraint c_da {m[0][1].da[5] == 8'd3;}
  constraint c_fd {m[1][1].fd[0][1] == 8'd4;}
  function new();
    foreach (m[i, j]) m[i][j] = new;
  endfunction
endclass

class Inner;
  rand Elem arr[2];
  function new();
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

class Outer;
  rand Inner m;
  constraint c {m.arr[0].dv[1] == 8'd5;}
  function new();
    m = new;
  endfunction
endclass

module t;
  initial begin
    automatic Grid g = new;
    automatic Outer o = new;
    void'(g.randomize());
    void'(o.randomize());
  end
endmodule
