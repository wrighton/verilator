// DESCRIPTION: Verilator: Specializations with matching type parameter values
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Matching type parameter values give one specialization (IEEE 1800-2023 8.25, 6.22.1)
class Count #(
    type T
);
  static int cnt;
  function new();
    ++cnt;
  endfunction
endclass

class CountDefault #(
    type T = int
);
  static int cnt;
  function new();
    ++cnt;
  endfunction
endclass

class CountVectorDefault #(
    type T = bit signed [31:0]
);
  static int cnt;
  function new();
    ++cnt;
  endfunction
endclass

module t;
  initial begin
    begin
      Count #(int) int_obj;
      Count #(bit signed [31:0]) vec_obj;
      Count #(bit signed [0:31]) asc_obj;
      Count #(bit signed [32:1]) offset_obj;
      Count #(bit [31:0]) unsigned_obj;
      Count #(logic signed [31:0]) logic_obj;
      int_obj = new;
      vec_obj = new;
      asc_obj = new;
      offset_obj = new;
      unsigned_obj = new;
      logic_obj = new;
      `checkd(Count#(int)::cnt, 2);
      `checkd(Count#(bit signed [31:0])::cnt, 2);
      `checkd(Count#(bit signed [0:31])::cnt, 1);
      `checkd(Count#(bit signed [32:1])::cnt, 1);
      `checkd(Count#(bit [31:0])::cnt, 1);
      `checkd(Count#(logic signed [31:0])::cnt, 1);
    end
    begin
      Count #(integer) integer_obj;
      Count #(int unsigned) uint_obj;
      Count #(byte) byte_obj;
      Count #(bit signed [7:0]) byte_vec_obj;
      Count #(time) time_obj;
      Count #(logic [63:0]) time_vec_obj;
      integer_obj = new;
      uint_obj = new;
      byte_obj = new;
      byte_vec_obj = new;
      time_obj = new;
      time_vec_obj = new;
      `checkd(Count#(integer)::cnt, 2);
      `checkd(Count#(int unsigned)::cnt, 2);
      `checkd(Count#(byte)::cnt, 2);
      `checkd(Count#(time)::cnt, 2);
    end
    begin
      CountDefault #(int) int_obj;
      CountDefault #(bit signed [31:0]) vec_obj;
      CountDefault default_obj;
      int_obj = new;
      vec_obj = new;
      default_obj = new;
      `checkd(CountDefault#()::cnt, 3);
    end
    begin
      CountVectorDefault #(int) int_obj;
      CountVectorDefault #(bit signed [31:0]) vec_obj;
      CountVectorDefault default_obj;
      int_obj = new;
      vec_obj = new;
      default_obj = new;
      `checkd(CountVectorDefault#()::cnt, 3);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
