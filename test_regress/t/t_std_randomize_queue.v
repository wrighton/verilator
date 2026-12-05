// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop;
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Test std::randomize() with queue and dynamic array variables

module t_std_randomize_queue;

  // Queue variables
  bit [7:0] q8[$];
  bit [31:0] q32[$];

  // Dynamic array variables
  bit [7:0] dyn8[];

  int i;

  initial begin
    int randomize_result;

    // Test: std::randomize with queue (no constraints)
    q8 = {8'd0, 8'd0, 8'd0};
    randomize_result = std::randomize(q8);
    `checkd(randomize_result, 1);

    // Test: std::randomize with queue and constraints
    q8 = {8'd0, 8'd0, 8'd0, 8'd0};
    randomize_result = std::randomize(q8) with {
      foreach (q8[j]) q8[j] > 8'd10 && q8[j] < 8'd100;
    };
    `checkd(randomize_result, 1);
    foreach (q8[j]) begin
      if (q8[j] <= 8'd10 || q8[j] >= 8'd100) `stop;
    end

    // Test: std::randomize with 32-bit queue
    q32 = {32'd0, 32'd0, 32'd0};
    randomize_result = std::randomize(q32) with {
      foreach (q32[k]) q32[k] < 32'd1000;
    };
    `checkd(randomize_result, 1);
    foreach (q32[k]) begin
      if (q32[k] >= 32'd1000) `stop;
    end

    // Test: std::randomize with dynamic array
    dyn8 = new[3];
    randomize_result = std::randomize(dyn8) with {
      foreach (dyn8[m]) dyn8[m] inside {[1:50]};
    };
    `checkd(randomize_result, 1);
    foreach (dyn8[m]) begin
      if (dyn8[m] < 1 || dyn8[m] > 50) `stop;
    end

    // Test: Multiple randomizations produce different values
    q8 = {8'd0, 8'd0, 8'd0};
    begin
      automatic int non_zero = 0;
      repeat (5) begin
        randomize_result = std::randomize(q8);
        `checkd(randomize_result, 1);
        foreach (q8[n]) if (q8[n] != 0) non_zero++;
      end
      // With 15 random 8-bit values, expect most non-zero
      if (non_zero < 10) `stop;
    end

    // Test: Size constraints resize a queue and a dynamic array before their elements are solved
    begin
      bit [6:0] qs[$];
      bit [4:0] ds[];
      bit [3:0] x;
      automatic int size = 5;
      automatic int differ = 0;
      ds = new[8];
      repeat (10) begin
        randomize_result = std::randomize(qs, ds, x) with {
          qs.size() == 3;
          size == ds.size();
          x < 4'd9;
          foreach (ds[j]) ds[j] > 5'(j);
          unique {ds};
        };
        `checkd(randomize_result, 1);
        `checkd(qs.size(), 3);
        `checkd(ds.size(), 5);
        `checkd(x < 4'd9, 1'b1);
        foreach (ds[j]) begin
          `checkd(ds[j] > 5'(j), 1'b1);
          for (int k = j + 1; k < 5; ++k) `checkd(ds[j] != ds[k], 1'b1);
        end
        if (qs[0] != qs[1] || qs[1] != qs[2]) differ++;
      end
      if (differ < 5) `stop;
    end

    // Test: A bounded queue is resized up to its bound, never past it
    begin
      localparam int QMAX = 4;
      bit [3:0] bq[$:QMAX - 1];
      bq = '{4'd1};
      randomize_result = std::randomize(bq) with { bq.size() == 4; };
      `checkd(randomize_result, 1);
      `checkd(bq.size(), 4);
      bq = '{4'd1};
      randomize_result = std::randomize(bq) with { bq.size() == 5; };
      `checkd(randomize_result, 0);
      `checkd(bq.size(), 1);
      `checkd(bq[0], 4'd1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
