// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A type query of an element of an instance array reads the element's specialized
// declaration, and leaves the declaration of each other instance sized by its own parameters

module leaf #(
    parameter int P = 9
);
  logic [P-1:0] x;
endmodule

module t;
  leaf #(.P(20)) arr[2] ();  // Overridden
  leaf dflt[2] ();  // Default
  if ($bits(arr[0].x) == 20) begin : g_arr
    localparam int OK = 1;
  end
  else begin : g_arr
    localparam int OK = 0;
  end
  if ($bits(dflt[1].x) == 9) begin : g_dflt
    localparam int OK = 1;
  end
  else begin : g_dflt
    localparam int OK = 0;
  end
  case ($bits(arr[1].x))
    20: begin : g_case
      localparam int OK = 1;
    end
    default: begin : g_case
      localparam int OK = 0;
    end
  endcase
  leaf #(.P(18)) item[2] ();
  case (18)  // A query as a case item
    $bits(item[0].x): begin : g_item
      localparam int OK = 1;
    end
    default: begin : g_item
      localparam int OK = 0;
    end
  endcase
  localparam int B_ARR = $bits(arr[1].x);  // A parameter value
  leaf #(.P(3)) three ();  // Specialized after the queries
  leaf #(.P(6)) six[2] ();

  initial begin
    `checkd(g_arr.OK, 1);
    `checkd(g_dflt.OK, 1);
    `checkd(g_case.OK, 1);
    `checkd(g_item.OK, 1);
    `checkd(B_ARR, 20);
    `checkd($bits(three.x), 3);
    `checkd($bits(six[1].x), 6);
    `checkd($bits(item[1].x), 18);
    `checkd($bits(arr[0].x), 20);
    `checkd($bits(dflt[0].x), 9);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
