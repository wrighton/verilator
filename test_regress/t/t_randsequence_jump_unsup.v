// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int count;

  function automatic int in_function();
    repeat (2) begin
      randsequence(main)
        main: { $finish; };
      endsequence
    end
    return 0;
  endfunction

  function automatic int in_function_inner();
    repeat (2) begin
      randsequence(main)
        main: { repeat (3) if (count == 5) $finish; };
      endsequence
    end
    return 0;
  endfunction

  always_comb begin
    for (int i = 0; i < 2; ++i) begin
      randsequence(main)
        main: { if (count == 5) $finish; };
      endsequence
    end
  end

  initial count = in_function() + in_function_inner();

  initial begin
    randsequence(main)
      main: { fork begin #1 break; end join };
    endsequence
  end

  final begin
    repeat (2) begin
      randsequence(main)
        main: { $finish; };
      endsequence
    end
  end

endmodule
