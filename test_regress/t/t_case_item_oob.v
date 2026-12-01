// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Out-of-range reads of 4-state unpacked array elements in case items, which read the
// --x-assign value of X (IEEE 1800-2023 7.4.6), here 0, and reads in range of elements of packed
// structures there

typedef struct packed {
  logic en_drop;
  logic [3:0] drop;
} act_t;

class pred;
  bit [2:0] pn[2];
  int idx[5] = '{-1, 2, 5, 0, 0};
  function int pick();
    act_t act[5];
    act[1] = '{en_drop: 1'b1, drop: 4'h3};
    priority case (1'b1)
      (act[pn[0]].en_drop && idx[pn[0]] != -1): return int'(act[pn[0]].drop);
      (act[pn[1]].en_drop && idx[pn[1]] != -1): return 7;
      default: return -1;
    endcase
  endfunction
  function int pick_unique();
    act_t act[5];
    act[1] = '{en_drop: 1'b1, drop: 4'h3};
    unique case (1'b1)
      // The value of a case item keeps the X of an out-of-range read, matching no value
      // verilator lint_off CASEWITHX
      act[pn[0]].en_drop: return int'(act[pn[0]].drop);
      // verilator lint_on CASEWITHX
      default: return -1;
    endcase
  endfunction
  function int pick_inside();
    act_t act[5];
    act[1] = '{en_drop: 1'b1, drop: 4'h3};
    case (act[pn[0]].drop) inside
      [4'h2 : 4'h4]: return 1;
      default: return 0;
    endcase
  endfunction
endclass

module t;
  logic [3:0] arr[5];
  bit [2:0] ai;
  logic [3:0] v;
  int r;

  initial begin
    automatic pred p = new;
    // In range
    p.pn = '{1, 0};
    `checkh(p.pick(), 3);
    `checkh(p.pick_unique(), 3);
    `checkh(p.pick_inside(), 1);

    // An element of a vector
    arr[1] = 4'h3;
    ai = 3'd1;
    priority case (1'b1)
      (arr[ai] == 4'h3): r = 1;
      default: r = 0;
    endcase
    `checkh(r, 1);
    ai = 3'd7;
    priority case (1'b1)
      (arr[ai] == 4'h3): r = 1;
      (arr[ai] == 4'h0): r = 2;
      default: r = 0;
    endcase
    `checkh(r, 2);
    unique case (1'b1)
      (arr[ai] == 4'h0): r = 3;
      default: r = 0;
    endcase
    `checkh(r, 3);
    case (arr[ai]) inside
      [4'h2 : 4'h4]: r = 4;
      default: r = 5;
    endcase
    `checkh(r, 5);

    // A casex item keeps its X's as written
    // verilator lint_off CASEX
    v = 4'b1101;
    casex (v)
      4'b1x0x: r = 1;
      default: r = 0;
    endcase
    `checkh(r, 1);
    v = 4'b0101;
    casex (v)
      4'b1x0x: r = 1;
      default: r = 0;
    endcase
    `checkh(r, 0);
    // verilator lint_on CASEX

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
