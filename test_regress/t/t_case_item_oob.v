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
// --x-assign value of X (IEEE 1800-2023 7.4.5), here 0

// With --x-assign 0, an element read out of range inside a case item's expression, or in the
// selector, reads as zero; as an item's own value it stays X
module sub (
    output bit done
);
  typedef struct packed {
    logic [3:0] a;
    logic [3:0] b;
  } s_t;
  s_t arr[5];
  int sel;

  // Out of range read inside an item's expression
  function automatic int pri();
    priority case (1'b1)
      (arr[sel].a == 4'd0): return 1;
      default: return 2;
    endcase
  endfunction

  // Out of range read in the selector
  function automatic int uni();
    unique case (arr[sel].b)
      4'd0: return 1;
      default: return 2;
    endcase
  endfunction

  // Out of range read as an item's own value: its X bits match anything
  // verilator lint_off CASEWITHX
  function automatic int ins();
    case (4'd5) inside
      arr[sel].a: return 1;
      default: return 2;
    endcase
  endfunction
  // verilator lint_on CASEWITHX

  initial begin
    foreach (arr[i]) arr[i] = '{a: 4'(i + 1), b: 4'(i + 6)};
    // In range
    sel = 2;
    `checkh(pri(), 2);
    `checkh(uni(), 2);
    `checkh(ins(), 2);
    sel = 4;
    `checkh(ins(), 1);
    // Out of range
    for (int k = 5; k < 8; k++) begin
      sel = k;
      `checkh(pri(), 1);
      `checkh(uni(), 1);
      `checkh(ins(), 1);
    end
    sel = -1;
    `checkh(pri(), 1);
    `checkh(uni(), 1);
    `checkh(ins(), 1);
    done = 1;
  end
endmodule

module t;
  wire sub_done;
  sub u_sub (.done(sub_done));
  logic [3:0] arr[5];
  bit [2:0] ai;
  logic [3:0] v;
  int r;

  initial begin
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

    wait (sub_done);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
