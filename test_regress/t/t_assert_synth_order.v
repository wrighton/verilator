// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Synthesis directives in one comment apply in any order, as they do with full_case first, up
// to another word: each case with full_case where no item matches reports it

module t;
  logic clk = 0;
  logic [1:0] sel = 2'd1;

  // synopsys full_case//note

  always @(posedge clk) begin
    unique0 case (sel)  // synopsys full_case parallel_case
      2'd0: ;
    endcase
    unique0 case (sel)  // synopsys parallel_case full_case
      2'd0: ;
    endcase
    unique0 case (sel)  /* synopsys parallel_case full_case */
      2'd0: ;
    endcase
    unique0 case (sel)  // synopsys parallel_case full_case"note"
      2'd0: ;
    endcase
    unique0 case (sel)  // pragmaparallel_case full_case
      2'd0: ;
    endcase
    unique0 case (sel)  // synopsys parallel_case full_case//note
      2'd0: ;
    endcase
    unique0 case (sel)  // synopsys parallel_case parallel_case other full_case
      2'd0: ;
    endcase
  end

  initial begin
    #5 clk = 1;
    #5 clk = 0;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
