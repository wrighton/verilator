// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A combinational process reads a net computed from what it wrote, after calling a method
// that reaches a variable the process does not write through many call paths

module t;

  logic [6:0] k;

  class Dec;
    function logic [6:0] d0(input logic [6:0] v, input logic [2:0] sel);
      case (sel)
        3'd0: return d1(v + 7'd0, v[2:0]);
        3'd1: return d1(v + 7'd1, v[2:0]);
        3'd2: return d1(v + 7'd2, v[2:0]);
        3'd3: return d1(v + 7'd3, v[2:0]);
        3'd4: return d1(v + 7'd4, v[2:0]);
        3'd5: return d1(v + 7'd5, v[2:0]);
        3'd6: return d1(v + 7'd6, v[2:0]);
        3'd7: return d1(v + 7'd7, v[2:0]);
      endcase
      return 7'd0;
    endfunction
    function logic [6:0] d1(input logic [6:0] v, input logic [2:0] sel);
      case (sel)
        3'd0: return d2(v + 7'd0, v[2:0]);
        3'd1: return d2(v + 7'd1, v[2:0]);
        3'd2: return d2(v + 7'd2, v[2:0]);
        3'd3: return d2(v + 7'd3, v[2:0]);
        3'd4: return d2(v + 7'd4, v[2:0]);
        3'd5: return d2(v + 7'd5, v[2:0]);
        3'd6: return d2(v + 7'd6, v[2:0]);
        3'd7: return d2(v + 7'd7, v[2:0]);
      endcase
      return 7'd0;
    endfunction
    function logic [6:0] d2(input logic [6:0] v, input logic [2:0] sel);
      case (sel)
        3'd0: return d3(v + 7'd0, v[2:0]);
        3'd1: return d3(v + 7'd1, v[2:0]);
        3'd2: return d3(v + 7'd2, v[2:0]);
        3'd3: return d3(v + 7'd3, v[2:0]);
        3'd4: return d3(v + 7'd4, v[2:0]);
        3'd5: return d3(v + 7'd5, v[2:0]);
        3'd6: return d3(v + 7'd6, v[2:0]);
        3'd7: return d3(v + 7'd7, v[2:0]);
      endcase
      return 7'd0;
    endfunction
    function logic [6:0] d3(input logic [6:0] v, input logic [2:0] sel);
      case (sel)
        3'd0: return d4(v + 7'd0, v[2:0]);
        3'd1: return d4(v + 7'd1, v[2:0]);
        3'd2: return d4(v + 7'd2, v[2:0]);
        3'd3: return d4(v + 7'd3, v[2:0]);
        3'd4: return d4(v + 7'd4, v[2:0]);
        3'd5: return d4(v + 7'd5, v[2:0]);
        3'd6: return d4(v + 7'd6, v[2:0]);
        3'd7: return d4(v + 7'd7, v[2:0]);
      endcase
      return 7'd0;
    endfunction
    function logic [6:0] d4(input logic [6:0] v, input logic [2:0] sel);
      case (sel)
        3'd0: return d5(v + 7'd0, v[2:0]);
        3'd1: return d5(v + 7'd1, v[2:0]);
        3'd2: return d5(v + 7'd2, v[2:0]);
        3'd3: return d5(v + 7'd3, v[2:0]);
        3'd4: return d5(v + 7'd4, v[2:0]);
        3'd5: return d5(v + 7'd5, v[2:0]);
        3'd6: return d5(v + 7'd6, v[2:0]);
        3'd7: return d5(v + 7'd7, v[2:0]);
      endcase
      return 7'd0;
    endfunction
    function logic [6:0] d5(input logic [6:0] v, input logic [2:0] sel);
      case (sel)
        3'd0: return d6(v + 7'd0, v[2:0]);
        3'd1: return d6(v + 7'd1, v[2:0]);
        3'd2: return d6(v + 7'd2, v[2:0]);
        3'd3: return d6(v + 7'd3, v[2:0]);
        3'd4: return d6(v + 7'd4, v[2:0]);
        3'd5: return d6(v + 7'd5, v[2:0]);
        3'd6: return d6(v + 7'd6, v[2:0]);
        3'd7: return d6(v + 7'd7, v[2:0]);
      endcase
      return 7'd0;
    endfunction
    function logic [6:0] d6(input logic [6:0] v, input logic [2:0] sel);
      case (sel)
        3'd0: return d7(v + 7'd0, v[2:0]);
        3'd1: return d7(v + 7'd1, v[2:0]);
        3'd2: return d7(v + 7'd2, v[2:0]);
        3'd3: return d7(v + 7'd3, v[2:0]);
        3'd4: return d7(v + 7'd4, v[2:0]);
        3'd5: return d7(v + 7'd5, v[2:0]);
        3'd6: return d7(v + 7'd6, v[2:0]);
        3'd7: return d7(v + 7'd7, v[2:0]);
      endcase
      return 7'd0;
    endfunction
    function logic [6:0] d7(input logic [6:0] v, input logic [2:0] sel);
      case (sel)
        3'd0: return d8(v + 7'd0, v[2:0]);
        3'd1: return d8(v + 7'd1, v[2:0]);
        3'd2: return d8(v + 7'd2, v[2:0]);
        3'd3: return d8(v + 7'd3, v[2:0]);
        3'd4: return d8(v + 7'd4, v[2:0]);
        3'd5: return d8(v + 7'd5, v[2:0]);
        3'd6: return d8(v + 7'd6, v[2:0]);
        3'd7: return d8(v + 7'd7, v[2:0]);
      endcase
      return 7'd0;
    endfunction
    function logic [6:0] d8(input logic [6:0] v, input logic [2:0] sel);
      case (sel)
        3'd0: return d9(v + 7'd0, v[2:0]);
        3'd1: return d9(v + 7'd1, v[2:0]);
        3'd2: return d9(v + 7'd2, v[2:0]);
        3'd3: return d9(v + 7'd3, v[2:0]);
        3'd4: return d9(v + 7'd4, v[2:0]);
        3'd5: return d9(v + 7'd5, v[2:0]);
        3'd6: return d9(v + 7'd6, v[2:0]);
        3'd7: return d9(v + 7'd7, v[2:0]);
      endcase
      return 7'd0;
    endfunction
    function logic [6:0] d9(input logic [6:0] v, input logic [2:0] sel);
      case (sel)
        3'd0: return d10(v + 7'd0, v[2:0]);
        3'd1: return d10(v + 7'd1, v[2:0]);
        3'd2: return d10(v + 7'd2, v[2:0]);
        3'd3: return d10(v + 7'd3, v[2:0]);
        3'd4: return d10(v + 7'd4, v[2:0]);
        3'd5: return d10(v + 7'd5, v[2:0]);
        3'd6: return d10(v + 7'd6, v[2:0]);
        3'd7: return d10(v + 7'd7, v[2:0]);
      endcase
      return 7'd0;
    endfunction
    function logic [6:0] d10(input logic [6:0] v, input logic [2:0] sel);
      return v ^ k;
    endfunction
  endclass

  Dec dec = new;
  logic [6:0] a;
  // verilator lint_off UNOPTFLAT
  logic [6:0] y;
  logic [6:0] z;
  wire [6:0] w = y + 7'd1;
  // verilator lint_on UNOPTFLAT
  always_comb begin
    y = dec.d0(a, a[5:3]);
    z = w;
  end

  initial begin
    for (int m = 0; m < 4; ++m) begin
      k = 7'(m * 5 + 3);
      a = 7'(m * 37 + 5);
      #1;
      `checkh(z, 7'(y + 7'd1));
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
