// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

typedef enum bit [1:0] {MODE_A, MODE_B, MODE_C} mode_e;

class Given;
  bit valid;
  int val;
  function bit is_set();
    return valid;
  endfunction
  function int value();
    return val;
  endfunction
endclass

class Child;
  Given size_given;
  Given mode_given;
  rand bit [3:0] depth;
  rand mode_e mode;
  constraint c_cfg {
    if (size_given.is_set()) {int'(depth) == size_given.value();}
    else {depth dist {[0:2] :/ 10, [3:8] :/ 60, [9:15] :/ 30};}
    if (mode_given.is_set()) {mode == mode_e'(mode_given.value());}
    else {mode dist {MODE_A :/ 40, MODE_B :/ 30, MODE_C :/ 30};}
  }
  function new();
    size_given = new;
    mode_given = new;
  endfunction
endclass

class Parent;
  rand Child items[];
  rand bit is_a[];
  constraint c_p {foreach (is_a[i]) is_a[i] == (items[i].mode == MODE_A);}
  function new();
    items = new[3];
    is_a = new[3];
    foreach (items[i]) items[i] = new;
  endfunction
endclass

module t;

  class branch_item;
    rand bit before_value[4];
    rand int unsigned arr[4];
    rand bit after_value[4];
    rand bit implied_value[4];
    bit sel;

    constraint branches_c {
      foreach (arr[i]) {
        before_value[i] dist {0 := 1, 1 := 3};
        sel -> implied_value[i] dist {0 := 1, 1 := 3};
        if (sel) {
          if ((i % 2) != 0) {
            arr[i] dist {i := 1, (i + 8) := 3};
          } else {
            arr[i] dist {i := 1, (i + 8) := 3};
          }
        } else {
          arr[i] dist {(i + 4) := 3, (i + 12) := 1};
        }
        after_value[i] dist {0 := 1, 1 := 3};
      }
    }
  endclass

  class inline_item;
    rand bit before_value[4];
    rand int unsigned arr[4];
    rand bit after_value[4];
  endclass

  class item;
    rand int unsigned arr[4];
    rand int unsigned wgt_zero;
    rand int unsigned wgt_nonzero;

    constraint wgt_c {
      wgt_zero inside {[1:10]};
      wgt_nonzero inside {[1:10]};
    }

    constraint dist_foreach_c {
      foreach (arr[i]) {
        arr[i] dist {0 :/ wgt_zero, [1:15] :/ wgt_nonzero};
      }
    }
  endclass

  initial begin
    static item it = new;
    int randomize_result;
    repeat (20) begin
      randomize_result = it.randomize();
      `checkd(randomize_result, 1);
      foreach (it.arr[i]) begin
        `checkd(it.arr[i] <= 32'd15, 1);
      end
    end

    begin
      localparam int N = 800;
      automatic branch_item b = new;
      automatic int hits;
      automatic int before_hits;
      automatic int after_hits;
      automatic int implied_hits;
      // Preambles before, inside and after recursive branches all survive.
      for (int select = 0; select < 2; select++) begin
        b.sel = (select != 0);
        hits = 0;
        before_hits = 0;
        after_hits = 0;
        implied_hits = 0;
        repeat (N / 4) begin
          randomize_result = b.randomize();
          `checkd(randomize_result, 1);
          foreach (b.arr[i]) begin
            if (b.sel) begin
              `checkd(b.arr[i] inside {i, (i + 8)}, 1);
              if (b.arr[i] == i + 8) hits++;
            end
            else begin
              `checkd(b.arr[i] inside {(i + 4), (i + 12)}, 1);
              if (b.arr[i] == i + 4) hits++;
            end
            if (b.before_value[i]) before_hits++;
            if (b.after_value[i]) after_hits++;
            if (b.implied_value[i]) implied_hits++;
          end
        end
        `check_range(hits, N * 65 / 100, N * 85 / 100);
        `check_range(before_hits, N * 65 / 100, N * 85 / 100);
        `check_range(after_hits, N * 65 / 100, N * 85 / 100);
        if (b.sel) `check_range(implied_hits, N * 65 / 100, N * 85 / 100);
      end
    end

    begin
      localparam int N = 800;
      automatic inline_item b = new;
      automatic int hits = 0;
      automatic int before_hits = 0;
      automatic int after_hits = 0;
      automatic bit select;
      for (int call_index = 0; call_index < N / 4; call_index++) begin
        select = (call_index % 2 != 0);
        randomize_result = b.randomize() with {
          foreach (arr[i]) {
            before_value[i] dist {0 := 1, 1 := 3};
            if (select) {
              arr[i] dist {i := 1, (i + 8) := 3};
            } else {
              arr[i] dist {(i + 4) := 3, (i + 12) := 1};
            }
            after_value[i] dist {0 := 1, 1 := 3};
          }
        };
        `checkd(randomize_result, 1);
        foreach (b.arr[i]) begin
          if (select) begin
            `checkd(b.arr[i] inside {i, (i + 8)}, 1);
            if (b.arr[i] == i + 8) hits++;
          end
          else begin
            `checkd(b.arr[i] inside {(i + 4), (i + 12)}, 1);
            if (b.arr[i] == i + 4) hits++;
          end
          if (b.before_value[i]) before_hits++;
          if (b.after_value[i]) after_hits++;
        end
      end
      `check_range(hits, N * 65 / 100, N * 85 / 100);
      `check_range(before_hits, N * 65 / 100, N * 85 / 100);
      `check_range(after_hits, N * 65 / 100, N * 85 / 100);
    end

    begin
      // Global coupling clones both conditional distributions into one foreach.
      automatic Parent par = new;
      par.items[1].size_given.valid = 1;
      par.items[1].size_given.val = 11;
      par.items[2].mode_given.valid = 1;
      par.items[2].mode_given.val = int'(MODE_B);
      repeat (5) begin
        randomize_result = par.randomize();
        `checkd(randomize_result, 1);
        `checkd(par.items[1].depth, 4'd11);
        `checkd(par.items[2].mode, MODE_B);
        foreach (par.items[i]) `checkd(par.is_a[i], (par.items[i].mode == MODE_A));
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
