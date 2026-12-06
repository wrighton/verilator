// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Many random variables of a wide type, each held below a bound of its size, as the fields of
// the registers of a register model, related and under soft constraints: randomize() takes the
// time of the bits the bounds leave them, not of the type's, so finishes within the CPU limit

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

class Block;
  rand Field f[200];
  rand bit en;
  rand int unsigned total;
  constraint total_c {total inside {[100 : 1000]};}
  constraint fields_c {
    foreach (f[i]) {
      if (i % 4 == 1) f[i].value > f[i-1].value;
      if (i < 8) soft f[i].value == data_t'(total);
      soft f[i].value == 0;
      if (en && i % 3 == 0) soft f[i].value == data_t'(15);
    }
  }
  function new();
    foreach (f[i]) f[i] = new(i % 8 == 0 ? 48 : 16);
  endfunction
endclass

module t;
  initial begin
    Block b;
    int randomize_result;
    b = new;
    repeat (2) begin
      randomize_result = b.randomize();
      `checkd(randomize_result, 1);
      foreach (b.f[i]) begin
        `checkd(b.f[i].value < (data_t'(1) << b.f[i].m_size), 1);
        if (i % 4 == 1) `checkd(b.f[i].value > b.f[i-1].value, 1);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
