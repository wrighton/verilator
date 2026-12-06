// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A variable wider than 64 bits of rand_mode off past its bound, or in a relation it fails,
// fails randomize(), reported as the solver reports it

typedef bit [2046:0] wide_t;

class Field;
  rand wide_t value;
  int unsigned m_size;
  constraint valid_c {
    if (2047 > m_size) {
      value < (wide_t'(1) << m_size);
    }
  }
  function new(int unsigned size);
    m_size = size;
  endfunction
endclass

class Pair;
  rand wide_t a;
  rand wide_t b;
  constraint a_c {a < (wide_t'(1) << 8);}
  constraint rel_c {b < a;}
endclass

module t;
  initial begin
    Field f;
    Pair p;
    int randomize_result;
    f = new(8);
    f.value = 300;
    f.value.rand_mode(0);
    randomize_result = f.randomize();
    `checkd(randomize_result, 0);
    p = new;
    p.a = 0;
    p.a.rand_mode(0);
    randomize_result = p.randomize();
    `checkd(randomize_result, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
