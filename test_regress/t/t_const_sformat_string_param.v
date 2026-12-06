// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A string formatted as is, folded where a constant is required

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  localparam string S = "abc";
  localparam string P = $sformatf("%s", S);

  function automatic string name(int i);
    return i == 1 ? "one" : "other";
  endfunction
  localparam string F = $sformatf("%s", name(1));

  // Compared, folded to a string constant
  localparam bit EMPTY = $sformatf("%s", string'("")) == "";
  localparam bit DIFFER = $sformatf("%s", string'("abc")) != "z";
  localparam bit CONCAT = $sformatf("%s", {"a", "b"}) == "ab";
  localparam bit PARAM = $sformatf("%s", S) == "abc";
  localparam bit COND = $sformatf("%s", (S == "abc") ? "y" : "n") == "y";

  // verilog_format: off
  // As the selector of a generate case
  generate
    case ($sformatf("%s", S))
      "abc": begin : g_sel
        localparam int SEL = 1;
      end
      default: begin : g_sel
        localparam int SEL = 0;
      end
    endcase
  endgenerate

  // As an item of a generate case
  generate
    case ("abc")
      $sformatf("%s", S): begin : g_item
        localparam int ITEM = 1;
      end
      default: begin : g_item
        localparam int ITEM = 0;
      end
    endcase
  endgenerate
  // verilog_format: on

  initial begin
    `checks(P, "abc");
    `checks(F, "one");
    `checkd(EMPTY, 1'b1);
    `checkd(DIFFER, 1'b1);
    `checkd(CONCAT, 1'b1);
    `checkd(PARAM, 1'b1);
    `checkd(COND, 1'b1);
    `checkd(g_sel.SEL, 1);
    `checkd(g_item.ITEM, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
