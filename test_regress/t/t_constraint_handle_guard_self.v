// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// IEEE 1800-2023 18.5.12 example: a rand handle of the class's own type compared in a guard
// compiles; randomizing a self-referential handle list is not yet supported at run time, so it is
// not run

class SList;
  rand int n;
  rand SList next;
  constraint sort {if (next != null) n < next.n;}
endclass

module t;
  initial begin
    automatic SList head = new;
    head.next = new;
    void'(head.randomize());
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
