// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A disable of a block in one iteration of a generate loop drops the deferred assertion reports
// pending in that iteration only (IEEE 1800-2023 16.4.4)

module t;
  int observed = 0;
  int final_ = 0;
  int label = 0;
  function automatic void count(ref int n);
    n = n + 1;
  endfunction
  for (genvar i = 0; i < 2; ++i) begin : g
    initial begin : b
      if (i == 1) begin
        #0;
        disable b;
      end
      assert #0 (0)
      else count(observed);
    end
    initial begin : c
      if (i == 1) begin
        #0;
        disable c;
      end
      assert final (0)
      else count(final_);
    end
    initial begin : d
      if (i == 1) #0;
      a :
      assert final (0)
      else count(label);
      if (i == 1) disable a;
    end
  end
  initial begin
    #2;
    if (observed != 1) $stop;
    if (final_ != 1) $stop;
    if (label != 1) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
