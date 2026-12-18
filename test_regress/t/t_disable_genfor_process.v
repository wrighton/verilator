// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A disable of a block in one iteration of a generate loop ends the process running that
// iteration's block only (IEEE 1800-2023 9.6.2), and drops the deferred assertion reports
// pending in it only (16.4.4)

module t;
  int r1 = 0, r3 = 0, r4 = 0, r5 = 0;
  int reached1 = 0, reached3 = 0, reached4 = 0, reached5 = 0;
  function automatic void inc(ref int n);
    n = n + 1;
  endfunction
  // Disabled from inside, by each iteration
  for (genvar i = 0; i < 2; ++i) begin : g1
    initial begin : b
      if (i == 0) begin
        #0;
        disable b;
      end else begin
        assert #0 (0)
        else inc(r1);
        #5;
        reached1 = 1;
      end
    end
  end
  // Disabled from inside, later
  for (genvar i = 0; i < 2; ++i) begin : g3
    initial begin : b
      if (i == 1) begin
        assert #0 (0)
        else inc(r3);
        #5;
        reached3 = 1;
      end else begin
        #1;
        disable b;
      end
    end
  end
  // Disabled from a fork branch inside
  for (genvar i = 0; i < 2; ++i) begin : g4
    initial begin : b
      fork
        begin
          if (i == 0) begin
            #1;
            #0;
            disable b;
          end else begin
            #1;
            assert #0 (0)
            else inc(r4);
            #5;
            reached4 = 1;
          end
        end
      join
    end
  end
  // Disabled from another process of the iteration
  for (genvar i = 0; i < 2; ++i) begin : g5
    initial begin : b
      if (i == 1) begin
        #1;
        assert #0 (0)
        else inc(r5);
        #5;
        reached5 = 1;
      end else begin
        #6;
      end
    end
    initial
      if (i == 0) begin
        #1;
        #0;
        disable b;
      end
  end
  initial begin
    #10;
    if (r1 != 1 || reached1 != 1) $stop;
    if (r3 != 1 || reached3 != 1) $stop;
    if (r4 != 1 || reached4 != 1) $stop;
    if (r5 != 1 || reached5 != 1) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
