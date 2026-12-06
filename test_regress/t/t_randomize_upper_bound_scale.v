// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Random variables of a wide type, each held below a bound of its size, as the fields of the
// registers of a register model, and related: randomize() spreads their values over the bits
// the bounds leave them, not over the type's, so finishes spreading within the CPU limit, and
// the values of one call differ from the last's

typedef bit [2047:0] data_t;

class Field;
  rand data_t value;
  int unsigned m_size;
  constraint valid_c {if (2048 > m_size) {value < (data_t'(1) << m_size);}}
  function new(int unsigned size);
    m_size = size;
  endfunction
endclass

class Block;
  rand Field f0;
  rand Field f1;
  rand Field f2;
  rand Field f3;
  rand Field f4;
  rand Field f5;
  rand Field f6;
  rand Field f7;
  rand int unsigned total;
  constraint total_c {total inside {[100 : 1000]};}
  constraint fields_c {
    f1.value > f0.value;
    f0.value + f4.value == data_t'(total);
  }
  function new();
    f0 = new(16);
    f1 = new(48);
    f2 = new(8);
    f3 = new(48);
    f4 = new(16);
    f5 = new(48);
    f6 = new(1);
    f7 = new(48);
  endfunction
endclass

module t;
  initial begin
    Block b;
    int randomize_result;
    data_t last[4];
    bit changed;
    b = new;
    for (int r = 0; r < 2; ++r) begin
      randomize_result = b.randomize();
      `checkd(randomize_result, 1);
      `checkd(b.f0.value < (data_t'(1) << 16), 1);
      `checkd(b.f1.value < (data_t'(1) << 48), 1);
      `checkd(b.f2.value < (data_t'(1) << 8), 1);
      `checkd(b.f3.value < (data_t'(1) << 48), 1);
      `checkd(b.f4.value < (data_t'(1) << 16), 1);
      `checkd(b.f5.value < (data_t'(1) << 48), 1);
      `checkd(b.f6.value < (data_t'(1) << 1), 1);
      `checkd(b.f7.value < (data_t'(1) << 48), 1);
      `checkd(b.f1.value > b.f0.value, 1);
      `checkd(b.f0.value + b.f4.value, data_t'(b.total));
      if (r > 0) changed = b.f1.value != last[0] || b.f3.value != last[1]
                           || b.f5.value != last[2] || b.f7.value != last[3];
      last = '{b.f1.value, b.f3.value, b.f5.value, b.f7.value};
    end
    `checkd(changed, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
