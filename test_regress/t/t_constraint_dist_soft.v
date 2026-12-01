// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// IEEE 1800-2023 18.5.13: a soft dist is a soft constraint, which a conflicting constraint or a
// disable soft removes, weights and all, while a hard dist keeps its weights

class SoftDist;
  rand bit [7:0] x;
  constraint c {soft x dist {[0 : 9] := 1};}
endclass

class HardAndSoftDist;
  rand bit [7:0] x;
  constraint h {x dist {[0 : 9] := 1};}
  constraint s {soft x dist {[100 : 109] := 1};}
endclass

class SoftDistRelation;
  rand bit [7:0] x;
  constraint c {
    soft x dist {[0 : 9] := 1};
    soft x > 5;
  }
endclass

module t;
  localparam int N = 400;

  initial begin
    begin
      // Test: a soft dist holds and weighs its items while nothing conflicts
      automatic SoftDist soft_dist = new;
      automatic int hits[10] = '{default: 0};
      automatic int randomize_result;
      soft_dist.srandom(1);
      repeat (N) begin
        randomize_result = soft_dist.randomize();
        `checkd(randomize_result, 1);
        `checkd(soft_dist.x < 10, 1);
        hits[soft_dist.x[3:0]]++;
      end
      foreach (hits[i]) `check_range(hits[i], 15, 70);
    end
    begin
      // Test: a disable soft removes a soft dist, so the variable is unconstrained
      automatic SoftDist soft_dist = new;
      automatic int in_range = 0;
      automatic int randomize_result;
      soft_dist.srandom(2);
      repeat (N) begin
        randomize_result = soft_dist.randomize() with {disable soft x;};
        `checkd(randomize_result, 1);
        in_range += int'(soft_dist.x < 10);
      end
      `check_range(in_range, 2, 40);
    end
    begin
      // Test: a soft dist yields to a conflicting hard constraint
      automatic SoftDist soft_dist = new;
      automatic int randomize_result;
      soft_dist.srandom(3);
      repeat (50) begin
        randomize_result = soft_dist.randomize() with {x == 50;};
        `checkd(randomize_result, 1);
        `checkd(soft_dist.x, 50);
      end
    end
    begin
      // Test: a hard dist and a conflicting soft dist; the hard one keeps its weights under a
      // disable soft
      automatic HardAndSoftDist hard_and_soft = new;
      automatic int hits[10] = '{default: 0};
      automatic int randomize_result;
      hard_and_soft.srandom(4);
      repeat (N) begin
        randomize_result = hard_and_soft.randomize();
        `checkd(randomize_result, 1);
        `checkd(hard_and_soft.x < 10, 1);
        randomize_result = hard_and_soft.randomize() with {disable soft x;};
        `checkd(randomize_result, 1);
        `checkd(hard_and_soft.x < 10, 1);
        hits[hard_and_soft.x[3:0]]++;
      end
      foreach (hits[i]) `check_range(hits[i], 15, 70);
    end
    begin
      // Test: a later soft constraint takes priority over a soft dist, and a disable soft
      // removes both
      automatic SoftDistRelation relation = new;
      automatic int in_range = 0;
      automatic int randomize_result;
      relation.srandom(5);
      repeat (N) begin
        randomize_result = relation.randomize();
        `checkd(randomize_result, 1);
        `checkd(relation.x inside {[6 : 9]}, 1);
        randomize_result = relation.randomize() with {disable soft x;};
        `checkd(randomize_result, 1);
        in_range += int'(relation.x < 10);
      end
      `check_range(in_range, 2, 40);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
