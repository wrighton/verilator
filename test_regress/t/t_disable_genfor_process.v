// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A disable of a block in one iteration of a generate loop ends the process running that
// iteration's block only (IEEE 1800-2023 9.6.2), and drops the deferred assertion reports
// pending in it only (16.4.4)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  int r1 = 0, r3 = 0, r4 = 0, r5 = 0;
  int reached1 = 0, reached3 = 0, reached4 = 0, reached5 = 0;
  int reached6[2], reached7[2], reached8[2][2];
  int n9[3], m9[3];
  logic c9 = 1'b1, k9 = 1'b0;
  function automatic void inc(ref int n);
    n = n + 1;
  endfunction
  // Disabled from inside, by each iteration
  for (genvar i = 0; i < 2; ++i) begin : g1
    initial begin : b
      if (i == 0) begin
        #0;
        disable b;
      end
      else begin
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
      end
      else begin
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
          end
          else begin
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
      end
      else begin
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
  // A task, disabled from another process of the iteration
  for (genvar i = 0; i < 2; ++i) begin : g6
    task automatic wait6();
      #5;
      reached6[i] = 1;
    endtask
    initial wait6();
    initial
      if (i == 0) begin
        #1;
        disable wait6;
      end
  end
  // A named fork, disabled from a process of the iteration
  for (genvar i = 0; i < 2; ++i) begin : g7
    initial begin
      fork : f
        begin
          #5;
          reached7[i] = 1;
        end
      join_none
      if (i == 0) begin
        #1;
        disable f;
      end
    end
  end
  // In nested loops, disabled from another process of one iteration of the inner one
  for (genvar i = 0; i < 2; ++i) begin : g8
    for (genvar j = 0; j < 2; ++j) begin : h
      initial begin : b
        #5;
        reached8[i][j] = 1;
      end
      initial
        if (i == 1 && j == 0) begin
          #1;
          disable b;
        end
    end
  end
  // The label of a deferred assertion, disabled in one iteration: only its report there is
  // dropped
  for (genvar i = 0; i < 3; ++i) begin : g9
    always @(c9 or k9) begin : p
      lab :
      assert #0 (c9)
      else inc(n9[i]);
      other :
      assert #0 (c9)
      else inc(m9[i]);
      if (k9 && i == 1) disable lab;
    end
  end
  initial begin
    #1 k9 = 1'b1;
    c9 = 1'b0;
  end
  initial begin
    #10;
    `checkd(n9[0], 1);
    `checkd(n9[1], 0);
    `checkd(n9[2], 1);
    `checkd(m9[0], 1);
    `checkd(m9[1], 1);
    `checkd(m9[2], 1);
    `checkd(r1, 1);
    `checkd(reached1, 1);
    `checkd(r3, 1);
    `checkd(reached3, 1);
    `checkd(r4, 1);
    `checkd(reached4, 1);
    `checkd(r5, 1);
    `checkd(reached5, 1);
    `checkd(reached6[0], 0);
    `checkd(reached6[1], 1);
    `checkd(reached7[0], 0);
    `checkd(reached7[1], 1);
    `checkd(reached8[0][0], 1);
    `checkd(reached8[0][1], 1);
    `checkd(reached8[1][0], 0);
    `checkd(reached8[1][1], 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
