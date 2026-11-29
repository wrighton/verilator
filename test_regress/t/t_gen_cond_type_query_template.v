// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A type query in a generate condition reads the declaration of the instance it names, from
// any operand position or generate block, and leaves the declaration of each other instance
// of the module sized by its own parameters

module leaf #(
    parameter int P = 9
);
  typedef logic [P-1:0] word_t;
  logic [P-1:0] x;
  word_t y;
endmodule

module pleaf #(
    parameter int P = 9
) (
    input logic [P-1:0] i,
    output logic [P-1:0] o
);
  logic [P-1:0] x;
  assign o = ~i;
endmodule

module mid #(
    parameter int Q = 4
);
  leaf #(.P(Q * 2)) l ();
endmodule

module t;
  leaf #(.P(20)) one ();
  leaf #(.P(18)) arr[2] ();
  leaf #(.P(6)) two ();
  leaf #(.P(7)) four ();
  leaf #(.P(11)) eleven ();
  mid md ();
  logic [8:0] i9, o9;
  logic [2:0] i3, o3;
  pleaf pdflt (
      .i(i9),
      .o(o9)
  );

  // An expression of the reference
  if ($bits(one.x + 1'b0) == 20) begin : g_expr
    localparam int OK = 1;
  end else begin : g_expr
    localparam int OK = 0;
  end
  if ($bits(arr[0].x + 1'b0) == 18) begin : g_expr_arr
    localparam int OK = 1;
  end else begin : g_expr_arr
    localparam int OK = 0;
  end
  // A type operator
  if ($bits(type(four.x)) == 7) begin : g_type
    localparam int OK = 1;
  end else begin : g_type
    localparam int OK = 0;
  end
  // A declaration of a type declared in the module
  if ($bits(eleven.y) == 11) begin : g_tdef
    localparam int OK = 1;
  end else begin : g_tdef
    localparam int OK = 0;
  end
  // Inside a generate block, an instance outside it, and one in it
  if (1) begin : g_blk
    leaf #(.P(13)) loc ();
    if ($bits(two.x) == 6) begin : g_two
      localparam int OK = 1;
    end else begin : g_two
      localparam int OK = 0;
    end
    if (1) begin : g_inner
      if ($size(loc.x) == 13) begin : g_loc
        localparam int OK = 1;
      end else begin : g_loc
        localparam int OK = 0;
      end
    end
  end
  // Through an instance of a module not specialized
  if ($bits(md.l.x) == 8) begin : g_shared
    localparam int OK = 1;
  end else begin : g_shared
    localparam int OK = 0;
  end
  localparam int B_SHARED = $bits(md.l.x);  // A parameter value
  // An instance with ports
  if ($bits(pdflt.x + 1'b0) == 9) begin : g_ports
    localparam int OK = 1;
  end else begin : g_ports
    localparam int OK = 0;
  end

  // Specialized after the queries
  leaf #(.P(3)) three ();
  leaf #(.P(5)) five ();
  leaf dflt ();
  mid #(.Q(3)) m3 ();
  pleaf #(.P(3)) p3 (
      .i(i3),
      .o(o3)
  );

  initial begin
    i9 = 9'h0f0;
    i3 = 3'b101;
    #1;
    `checkd(g_expr.OK, 1);
    `checkd(g_expr_arr.OK, 1);
    `checkd(g_type.OK, 1);
    `checkd(g_tdef.OK, 1);
    `checkd(g_blk.g_two.OK, 1);
    `checkd(g_blk.g_inner.g_loc.OK, 1);
    `checkd(g_shared.OK, 1);
    `checkd(B_SHARED, 8);
    `checkd(g_ports.OK, 1);
    `checkd($bits(p3.x), 3);
    `checkd(o3, 3'b010);
    `checkd(o9, 9'h10f);
    `checkd($bits(three.x), 3);
    `checkd($bits(three.y), 3);
    `checkd($bits(five.x), 5);
    `checkd($bits(five.y), 5);
    `checkd($bits(dflt.x), 9);
    `checkd($bits(m3.l.x), 6);
    `checkd($bits(md.l.x), 8);
    `checkd($bits(one.x), 20);
    `checkd($bits(arr[1].x), 18);
    `checkd($bits(g_blk.loc.x), 13);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
