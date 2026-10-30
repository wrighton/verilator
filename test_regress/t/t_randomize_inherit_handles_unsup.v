// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A hierarchy of classes, each with a rand handle of its base class, with a constraint: its
// constraints are cloned for each path of rand handles, 2047 here

class D0;
  rand bit [3:0] w;
  constraint c_w {w > 4'd2;}
endclass

class D1 extends D0;
  rand D0 h1;
endclass

class D2 extends D1;
  rand D1 h2;
endclass

class D3 extends D2;
  rand D2 h3;
endclass

class D4 extends D3;
  rand D3 h4;
endclass

class D5 extends D4;
  rand D4 h5;
endclass

class D6 extends D5;
  rand D5 h6;
endclass

class D7 extends D6;
  rand D6 h7;
endclass

class D8 extends D7;
  rand D7 h8;
endclass

class D9 extends D8;
  rand D8 h9;
endclass

class D10 extends D9;
  rand D9 h10;
endclass

class D11 extends D10;
  rand D10 h11;
endclass

module t;
  initial begin
    automatic D11 d = new;
    void'(d.randomize());
  end
endmodule
