// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// $sampled in methods of objects

module t;
  logic clk = 0;
  logic [7:0] in = 0;
  logic [3:0][7:0] wide = 0;

  class Cls;
    logic [7:0] offset;
    function new(logic [7:0] value);
      offset = value + $sampled(in);
    endfunction
    function logic [7:0] get();
      return $sampled(in) + offset;
    endfunction
    virtual function logic [7:0] get_virtual(int index);
      return $sampled(wide)[index] + offset;
    endfunction
  endclass

  Cls a;
  Cls b;
  logic [7:0] got_a = 0;
  logic [7:0] got_b = 0;
  logic [7:0] got_new = 0;

  always @(posedge clk) begin
    automatic Cls c = new(1);
    got_a <= a.get();
    got_b <= b.get_virtual(2);
    got_new <= c.offset;
  end

  initial begin
    a = new(10);
    b = new(20);
    for (int i = 0; i < 5; ++i) begin
      #5;
      in = in + 3;
      wide[2] = in;
      clk = 1;
      #1;
      `checkh(got_a, 8'(3 * i + 10));
      `checkh(got_b, 8'(3 * i + 20));
      `checkh(got_new, 8'(3 * i + 1));
      #4 clk = 0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
