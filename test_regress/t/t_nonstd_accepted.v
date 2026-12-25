// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// What IEEE 1800-2023 does not allow, but simulates with NONSTD off

// verilator lint_off NONSTD
// verilator lint_off IEEEMAYDEPRECATE

module Params #(
    parameter int A = 1,
    parameter int B = 2,
    parameter int C = 3
);
endmodule

class ClassParams #(
    int A = 1,
    type T = int,
    int C = 3
);
  static function int sum();
    return A + $bits(T) + C;
  endfunction
endclass

module LateTimeunit (
    output realtime woken
);
  int earlier;
  initial #3 woken = $realtime;
  timeunit 10ns; timeprecision 1ps;
endmodule

module t;
  timeunit 1ns; timeprecision 1ps;

  import "DPI-C" function void dpii_ref(
    ref int x,
    const ref int y
  );
  import "DPI-C" function int dpii_open(
    input int i[],
    output int o[]
  );

  // IEEE 1800-2023 23.10.2
  Params #(10, .C(5)) orderedFirst ();
  Params #(.C(7), 11) namedFirst ();

  // IEEE 1800-2023 3.14.2.2
  realtime woken;
  LateTimeunit lateTimeunit (.woken);

  // IEEE 1800-2023 9.2.2.4
  bit clk = 0;
  always #5 clk = ~clk;
  int count = 0;
  int delayed = 0;
  int falling = 0;
  int intra = 0;
  always_ff @(posedge clk) begin
    count <= count + 1;
    #1 delayed = count;
  end
  always_ff @(posedge clk) begin
    @(negedge clk);
    falling <= falling + count;
  end
  always_ff @(posedge clk) intra = #2 count;

  // IEEE 1800-2023 10.6.1
  logic [15:0] vec;
  logic [7:0] low;
  logic [3:0] high;

  // IEEE 1800-2023 6.24.1
  string text;

  int value;
  int other;

  initial begin
    `checkd(orderedFirst.A, 10);
    `checkd(orderedFirst.B, 2);
    `checkd(orderedFirst.C, 5);
    `checkd(namedFirst.A, 1);
    `checkd(namedFirst.B, 11);
    `checkd(namedFirst.C, 7);
    `checkd(ClassParams#(4, .C(6))::sum(), 42);
    `checkd(ClassParams#(5, .T(byte))::sum(), 16);

    vec = 16'h1234;
    low = 8'haa;
    high = 4'h7;
    assign vec[7:0] = low;
    #1;
    `checkh(vec, 16'h12aa);
    low = 8'h11;
    assign vec[15:12] = high;
    #1;
    `checkh(vec, 16'h7211);
    vec = 16'hffff;
    high = 4'h5;
    #1;
    `checkh(vec, 16'h5f11);
    deassign vec[7:0];
    vec = 16'h0000;
    #1;
    `checkh(vec, 16'h5000);

    @(posedge clk);  // Time 5
    `checkd(delayed, 0);
    #1.5;
    `checkd(delayed, 1);
    #1;
    `checkd(intra, 0);
    @(posedge clk);  // Time 15
    `checkd(falling, 1);
    #2.5;
    `checkd(delayed, 2);
    `checkd(intra, 1);

    text = "AB";
    `checkr(real'(text), 16706.0);
    `checkr(real'({text, "C"}), 4276803.0);
    text = "ABCDEFGHIJ";  // The bits of "CDEFGHIJ"
    `checkr(real'(text), 4847075267103443274.0);
    text = "";
    `checkr(real'(text), 0.0);

    value = 3;
    other = 4;
    dpii_ref(value, other);
    `checkd(value, 34);
    `checkd(other, 4);
    `checkd(dpii_open(value, other), 0);
    `checkd(other, 35);

    #20;
    `checkr(woken, 3.0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
