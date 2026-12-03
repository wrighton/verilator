// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Randomization under --protect-ids: the generated code names no variable of a constraint

typedef struct {
  rand bit [3:0] secret_lo;
  rand bit [3:0] secret_hi;
} secret_pair_t;

class SecretInner;
  rand bit [6:0] secret_member;
endclass

class Holder;
  rand SecretInner secret_object;
  rand secret_pair_t secret_pair;
  constraint member_c {secret_object.secret_member inside {[10 : 20]};}
  constraint pair_c {secret_pair.secret_lo < secret_pair.secret_hi;}
  function new;
    secret_object = new;
  endfunction
endclass

typedef enum bit [2:0] {
  KIND_LO = 3'd1,
  KIND_HI = 3'd6
} kind_t;

class Kinds;
  rand kind_t secret_kind;
  rand bit [3:0] bv5;  // Named like a bit-vector literal, which must not keep its name
  rand bit [7:0] secret_dyn[];
  rand bit [3:0] secret_late;
  rand bit [7:0] secret_array[4];
  rand bit [7:0] secret_queue[$];
  randc bit [2:0] secret_cyclic;
  rand bit [3:0] secret_soft;
  rand bit [3:0] secret_dist;
  rand bit [3:0] secret_first;
  rand bit [3:0] secret_unique[3];
  constraint array_c {foreach (secret_array[i]) secret_array[i] == 8'(i * 3);}
  constraint queue_c {
    secret_queue.size() == 3;
    foreach (secret_queue[i]) secret_queue[i] > 8'd200;
  }
  constraint soft_c {soft secret_soft == 4'd9;}
  constraint dist_c {
    secret_dist dist {
      4'd2 := 1,
      4'd5 := 1
    };
  }
  constraint order_c {
    secret_first < 4'd8;
    solve secret_first before secret_soft;
  }
  constraint kind_c {
    secret_kind != KIND_HI;
    bv5 == 4'(secret_kind) + 4'd7;
  }
  // The name of the size of a dynamic array in a solve-before, with no size constraint
  constraint size_name_c {
    solve secret_dyn.size before secret_late;
    secret_late < 4'd5;
  }
  constraint unique_c {
    unique {secret_unique};
    foreach (secret_unique[i]) secret_unique[i] < 4'd3;
  }
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic Kinds k = new;
    automatic int ok;
    repeat (20) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.secret_object.secret_member inside {[10 : 20]}, 1'b1);
      `checkd(h.secret_pair.secret_lo < h.secret_pair.secret_hi, 1'b1);
      ok = k.randomize();
      `checkd(ok, 1);
      foreach (k.secret_array[i]) `checkd(k.secret_array[i], 8'(i * 3));
      `checkd(k.secret_queue.size(), 3);
      foreach (k.secret_queue[i]) `checkd(k.secret_queue[i] > 8'd200, 1'b1);
      `checkd(k.secret_soft, 9);
      `checkd(k.secret_dist == 2 || k.secret_dist == 5, 1'b1);
      `checkd(k.secret_first < 8, 1'b1);
      `checkd(k.secret_unique[0] != k.secret_unique[1], 1'b1);
      `checkd(k.secret_unique[0] != k.secret_unique[2], 1'b1);
      `checkd(k.secret_unique[1] != k.secret_unique[2], 1'b1);
      `checkd(k.secret_kind, KIND_LO);
      `checkd(k.bv5, 4'd8);
      `checkd(k.secret_late < 4'd5, 1'b1);
    end
    k.secret_soft.rand_mode(0);
    k.secret_soft = 4'd3;
    ok = k.randomize();
    `checkd(ok, 1);
    `checkd(k.secret_soft, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
