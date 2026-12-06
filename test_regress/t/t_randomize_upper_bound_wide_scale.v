// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The fields of the registers of a register model randomized through a random configuration,
// each wider than 64 bits and held below a bound of its size: randomize() takes the time of a
// 64-bit field's, so finishes within the CPU time limit

typedef bit [2047:0] data_t;

class Field;
  rand data_t value;
  int unsigned m_size;
  constraint valid_c {
    if (2048 > m_size) {
      value < (data_t'(1) << m_size);
    }
  }
  function new(int unsigned size);
    m_size = size;
  endfunction
endclass

class Reg;
  rand Field f[4];
  function new();
    foreach (f[i]) f[i] = new(1 + (i * 7) % 32);
  endfunction
endclass

class Block;
  rand Reg r[];
  function new(int n);
    r = new[n];
    foreach (r[i]) r[i] = new;
  endfunction
endclass

class Cfg;
  rand Block b;
  function new(int n);
    b = new(n);
  endfunction
endclass

module t;
  initial begin
    Cfg c;
    int randomize_result;
    c = new(512);
    repeat (2) begin
      randomize_result = c.randomize();
      `checkd(randomize_result, 1);
      foreach (c.b.r[i]) begin
        foreach (c.b.r[i].f[j]) begin
          `checkd(c.b.r[i].f[j].value < (data_t'(1) << c.b.r[i].f[j].m_size), 1);
        end
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
