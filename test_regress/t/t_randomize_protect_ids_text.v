// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Under --protect-ids, constraint text built before it is given to the solver, as for a foreach
// over an array of a member object, names the variables as protected, as the solver's names of
// them are, so that randomize() solves

class SecretBox;
  rand bit [7:0] secret_items[$];
  rand bit [7:0] secret_cells[3];
  constraint c_items {foreach (secret_items[i]) secret_items[i] < 8'd50;}
endclass

class SecretRow;
  rand bit [7:0] secret_cells[3];
endclass

class SecretHolder;
  rand SecretBox secret_box;
  rand bit [3:0] secret_count;
  rand SecretRow secret_boxes[2];
  constraint c {
    secret_box.secret_items.size() == 32'(secret_count);
    secret_count inside {[1 : 4]};
    foreach (secret_boxes[k]) secret_boxes[k].secret_cells[1] == 8'(k + 4);
    unique {secret_box.secret_cells};
  }
  function new();
    secret_box = new;
    foreach (secret_boxes[k]) secret_boxes[k] = new;
  endfunction
endclass

module t;
  initial begin
    automatic SecretHolder h = new;
    int randomize_result;
    repeat (10) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1)
      `checkd(h.secret_box.secret_items.size(), 32'(h.secret_count))
      foreach (h.secret_box.secret_items[i]) `checkd(h.secret_box.secret_items[i] < 8'd50, 1'b1)
      foreach (h.secret_boxes[k]) `checkd(h.secret_boxes[k].secret_cells[1], 8'(k + 4))
      `checkd(h.secret_box.secret_cells[0] != h.secret_box.secret_cells[1]
              && h.secret_box.secret_cells[0] != h.secret_box.secret_cells[2]
              && h.secret_box.secret_cells[1] != h.secret_box.secret_cells[2], 1'b1)
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
