// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0h exp=%0h (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// $value$plusargs into a part of a packed variable, or an element
module t;
  typedef struct packed {
    logic [7:0] high;
    logic [23:0] low;
  } pair_t;

  logic [31:0] w32;
  logic [95:0] w96;
  pair_t pair;
  logic [3:0][7:0] elements;
  logic [71:0] queue[$];
  struct {
    logic [7:0] above;
    logic [7:0] value;
    logic [7:0] below;
  } unpacked;
  logic [7:0] small_queue[$];
  int change = 0;
  int one = 1;
  int calls = 0;
  int code;

  function automatic int next();
    ++calls;
    return calls;
  endfunction

  // No latch, though the part is only written if there is the argument
  logic [15:0] comb_out;
  always_comb begin
    comb_out[7:0] = 8'h55;
    if ($value$plusargs("HEX=%h", comb_out[15:8]) == 0) comb_out[15:8] = 0;
  end
  logic [15:0] comb_part;
  always_comb void'($value$plusargs("HEX=%h", comb_part[15:8]));
  assign comb_part[7:0] = 8'h66;

  initial begin
    w32 = '1;
    code = $value$plusargs("HEX=%h", w32[7:0]);
    `checkh(code, 1);
    `checkh(w32, 32'hffffff12);
    w32 = '1;
    code = $value$plusargs("HEX=%h", w32[19:4]);
    `checkh(code, 1);
    `checkh(w32, 32'hfff0012f);
    pair = '1;
    code = $value$plusargs("HEX=%h", pair.low);
    `checkh(code, 1);
    `checkh(pair, 32'hff000012);
    pair = '1;
    code = $value$plusargs("HEX=%h", pair.high);
    `checkh(code, 1);
    `checkh(pair, 32'h12ffffff);
    w96 = '1;
    code = $value$plusargs("STR=%s", w96[79:8]);
    `checkh(code, 1);
    `checkh(w96, 96'hffff000000000000616263ff);
    elements = '1;
    code = $value$plusargs("HEX=%h", elements[one]);
    `checkh(code, 1);
    `checkh(elements, 32'hffff12ff);
    queue = '{'1, '1};
    code = $value$plusargs("HEX=%h", queue[1]);
    `checkh(code, 1);
    `checkh(queue[1], 72'h12);

    // Without the argument, or with a wrong format, the value stays
    w32 = '1;
    code = $value$plusargs("NONE=%h", w32[19:4]);
    `checkh(code, 0);
    `checkh(w32, '1);
    w96 = '1;
    code = $value$plusargs("NONE=%h", w96[71:0]);
    `checkh(code, 0);
    `checkh(w96, '1);
    code = $value$plusargs("HEX=%k", w96);
    `checkh(code, 0);
    `checkh(w96, '1);

    // The position is evaluated once
    elements = '1;
    if ($value$plusargs("HEX=%h", elements[next()]) == 0) $stop;
    `checkh(calls, 1);
    `checkh(elements, 32'hffff12ff);

    // In an event control, where no assignment can follow
    unpacked.above = '1;
    unpacked.value = '1;
    unpacked.below = '1;
    small_queue = '{'1, '1, '1};
    fork
      @($value$plusargs("HEX=%h", unpacked.value) or change);
      @($value$plusargs("HEX=%h", small_queue[1]) or change);
      #1 change = 1;
    join
    `checkh(unpacked.above, 8'hff);
    `checkh(unpacked.value, 8'h12);
    `checkh(unpacked.below, 8'hff);
    `checkh(small_queue[0], 8'hff);
    `checkh(small_queue[1], 8'h12);
    `checkh(small_queue[2], 8'hff);

    #1;
    `checkh(comb_out, 16'h1255);
    `checkh(comb_part, 16'h1266);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
