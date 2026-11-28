// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The elements of a slice of a dynamic array past its end are new events, each its own
// (IEEE 1800-2023 7.4.5), not the same one

module t;
  typedef event ev2_t[2];
  event d[];
  event s[];
  ev2_t pd[];
  ev2_t ps[];
  int hits1, hits2, hits3, phits1, phits2;

  initial begin
    d = new[1];
    s = d[0:3];
    pd = new[1];
    ps = pd[0:2];
    fork
      forever begin
        @(s[1]);
        ++hits1;
      end
      forever begin
        @(s[2]);
        ++hits2;
      end
      forever begin
        @(s[3]);
        ++hits3;
      end
      forever begin
        @(ps[1][0]);
        ++phits1;
      end
      forever begin
        @(ps[2][0]);
        ++phits2;
      end
    join_none
    #1;
    ->s[2];
    ->ps[2][0];
    #1;
    `checkd(hits1, 0);
    `checkd(hits2, 1);
    `checkd(hits3, 0);
    `checkd(phits1, 0);
    `checkd(phits2, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
