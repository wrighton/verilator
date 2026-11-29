// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A type query in a generate condition of a reference into an instance reads the
// instance's specialized declaration, and leaves the declaration of each instance sized by
// its own parameters

module leaf #(
    parameter int P = 9
);
  logic [P-1:0] x;
  logic [3:0] arr[P];
endmodule

module t;
  leaf #(.P(22)) one ();  // Overridden
  leaf two ();  // Default, queried before a specialization of the same module
  if ($bits(two.x) == 9) begin : g_bits_two
    localparam int OK = 1;
  end
  else begin : g_bits_two
    localparam int OK = 0;
  end
  leaf #(.P(7)) seven ();
  leaf #(.P(18)) eighteen ();

  if ($bits(one.x) == 22) begin : g_bits_one
    localparam int OK = 1;
  end
  else begin : g_bits_one
    localparam int OK = 0;
  end
  if ($size(one.arr) == 22 && $left(one.x) == 21 && $right(one.x) == 0 && $high(one.arr) == 21)
  begin : g_dims_one
    localparam int OK = 1;
  end
  else begin : g_dims_one
    localparam int OK = 0;
  end
  case ($bits(seven.x))
    7: begin : g_case_seven
      localparam int OK = 1;
    end
    default: begin : g_case_seven
      localparam int OK = 0;
    end
  endcase
  case (18)  // A query as a case item
    $bits(eighteen.x): begin : g_item_eighteen
      localparam int OK = 1;
    end
    default: begin : g_item_eighteen
      localparam int OK = 0;
    end
  endcase
  leaf #(.P(5)) five ();  // Specialized after the queries
  for (genvar i = 0; i < $size(one.arr); ++i) begin : g_for
    localparam int K = i;
  end

  initial begin
    `checkd(g_bits_two.OK, 1);
    `checkd(g_bits_one.OK, 1);
    `checkd(g_dims_one.OK, 1);
    `checkd(g_case_seven.OK, 1);
    `checkd(g_item_eighteen.OK, 1);
    `checkd(g_for[21].K, 21);
    `checkd($bits(one.x), 22);
    `checkd($bits(two.x), 9);
    `checkd($bits(seven.x), 7);
    `checkd($bits(eighteen.x), 18);
    `checkd($bits(five.x), 5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
