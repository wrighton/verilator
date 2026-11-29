// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input wire clk,
    output reg [31:0] cyc
);
  typedef struct {
    logic [3:0] a;
    logic [6:0] b;
  } us_t;

  // Forced from C++ through its public force enable and value, and in code
  us_t s  /*verilator forceable*/;
  us_t c;
  us_t k;

  initial begin
    cyc = 0;
    s.a = 4'h1;
    s.b = 7'h23;
    k.a = 4'h9;
    k.b = 7'h4a;
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    c = s;
    case (cyc)
      0: `checkh({s.a, s.b, c.a, c.b}, {4'h1, 7'h23, 4'h1, 7'h23})
      2: begin
        `checkh({s.a, s.b, c.a, c.b}, {4'h5, 7'h67, 4'h5, 7'h67})
        force s.a = 4'h9;
      end
      3: begin
        `checkh({s.a, s.b, c.a, c.b}, {4'h9, 7'h67, 4'h9, 7'h67})
        release s.a;
      end
      4: `checkh({s.a, s.b, c.a, c.b}, {4'h5, 7'h67, 4'h5, 7'h67})
      6: begin
        `checkh({s.a, s.b, c.a, c.b}, {4'h9, 7'h23, 4'h9, 7'h23})
        force s = k;
      end
      7: begin
        `checkh({s.a, s.b, c.a, c.b}, {4'h9, 7'h4a, 4'h9, 7'h4a})
        force s.b = 7'h11;
      end
      8: begin
        `checkh({s.a, s.b, c.a, c.b}, {4'h9, 7'h11, 4'h9, 7'h11})
        release s.b;
      end
      9: begin
        `checkh({s.a, s.b, c.a, c.b}, {4'h9, 7'h4a, 4'h9, 7'h4a})
        release s;
      end
      10: begin
        `checkh({s.a, s.b, c.a, c.b}, {4'h9, 7'h4a, 4'h9, 7'h4a})
        $write("*-* All Finished *-*\n");
        $finish;
      end
      default: ;
    endcase
  end
endmodule
